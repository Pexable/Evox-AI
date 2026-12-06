import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/providers.dart';
import '../../../core/voice/audio_capture.dart';
import '../../../core/wake/wake_words.dart';
import '../../auth/presentation/auth_controller.dart';

enum VoicePhase { idle, recording, transcribing }

/// Recordings longer than this stop by themselves and are sent.
const maxRecordingSeconds = 60;

/// Hands-free recording (after the wake word) stops by itself when you stop talking.
/// The first second measures the room noise; speech means louder than noise + [speechMarginDb]
/// (never below [minSpeechDb], never above [maxSpeechDb]). [silenceTicks] quiet checks (every
/// 250 ms) in a row end the recording, nothing said for [noSpeechTicks] checks cancels it, and a
/// hands-free recording never lasts longer than [autoStopMaxTicks] checks (15 s).
const speechDb = -35.0; // used until the room noise is measured
const speechMarginDb = 10.0;
const minSpeechDb = -50.0;
const maxSpeechDb = -28.0;
const calibrationTicks = 4;
const silenceTicks = 6;
const noSpeechTicks = 28;
const autoStopMaxTicks = 60;

/// Anything shorter than this (16 kHz, 16-bit mono = 32000 bytes/second) is a mis-tap.
const _minWavBytes = 6400; // 0.2 s

class VoiceState {
  const VoiceState({
    this.phase = VoicePhase.idle,
    this.seconds = 0,
    this.error,
    this.transcript,
    this.speakReplies = false,
    this.speaking = false,
  });

  final VoicePhase phase;
  final int seconds;
  final String? error;

  /// A finished transcript waiting for the chat page to take it.
  final String? transcript;
  final bool speakReplies;
  final bool speaking;

  VoiceState copyWith({
    VoicePhase? phase,
    int? seconds,
    String? error,
    bool clearError = false,
    String? transcript,
    bool clearTranscript = false,
    bool? speakReplies,
    bool? speaking,
  }) =>
      VoiceState(
        phase: phase ?? this.phase,
        seconds: seconds ?? this.seconds,
        error: clearError ? null : (error ?? this.error),
        transcript: clearTranscript ? null : (transcript ?? this.transcript),
        speakReplies: speakReplies ?? this.speakReplies,
        speaking: speaking ?? this.speaking,
      );
}

class VoiceController extends Notifier<VoiceState> {
  Timer? _timer;
  Timer? _levelTimer;
  AudioCapture? _capture;
  bool _disposed = false;
  bool _autoStop = false;

  @override
  VoiceState build() {
    ref.onDispose(() {
      _disposed = true;
      _timer?.cancel();
      _levelTimer?.cancel();
      if (state.phase == VoicePhase.recording) {
        _capture?.cancel();
      }
    });
    return const VoiceState();
  }

  /// Starts recording. Does nothing while busy.
  /// With [autoStop] the recording ends by itself after you stop talking (hands-free).
  Future<void> start({bool autoStop = false}) async {
    if (state.phase != VoicePhase.idle) return;
    await stopSpeaking();
    final AudioCapture capture = ref.read(audioCaptureProvider);
    _capture = capture;
    _autoStop = autoStop;
    bool granted;
    try {
      granted = await capture.start();
    } catch (_) {
      if (_disposed) return;
      state = state.copyWith(error: 'মাইক্রোফোন চালু করা যায়নি।');
      return;
    }
    if (_disposed) return;
    if (!granted) {
      state = state.copyWith(
        error:
            'মাইক্রোফোনের অনুমতি দরকার। ফোনের Settings → Apps → EVOX AI → Permissions থেকে Microphone চালু করুন।',
      );
      return;
    }
    state = state.copyWith(
      phase: VoicePhase.recording,
      seconds: 0,
      clearError: true,
      clearTranscript: true,
    );
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final next = state.seconds + 1;
      state = state.copyWith(seconds: next);
      if (next >= maxRecordingSeconds) {
        finish();
      }
    });
    if (autoStop) _watchLevel(capture);
  }

  void _watchLevel(AudioCapture capture) {
    final samples = <double>[];
    var threshold = speechDb;
    var calibrated = false;
    var heardSpeech = false;
    var quiet = 0;
    var waited = 0;
    var total = 0;
    var busy = false;
    _levelTimer?.cancel();
    _levelTimer = Timer.periodic(const Duration(milliseconds: 250), (timer) async {
      if (busy || _disposed || state.phase != VoicePhase.recording) return;
      busy = true;
      final db = await capture.level();
      busy = false;
      if (db == null || _disposed || state.phase != VoicePhase.recording) return;
      total++;
      if (!calibrated) {
        samples.add(db);
        if (db > maxSpeechDb) heardSpeech = true; // already talking loudly
        if (samples.length >= calibrationTicks) {
          final floor = samples.reduce((a, b) => a < b ? a : b);
          threshold = (floor + speechMarginDb).clamp(minSpeechDb, maxSpeechDb).toDouble();
          calibrated = true;
        }
        return;
      }
      if (db > threshold) {
        heardSpeech = true;
        quiet = 0;
      } else if (heardSpeech) {
        if (++quiet >= silenceTicks) {
          timer.cancel();
          await finish();
          return;
        }
      } else if (++waited >= noSpeechTicks) {
        timer.cancel();
        await cancel();
        return;
      }
      if (total >= autoStopMaxTicks) {
        timer.cancel();
        if (heardSpeech) {
          await finish();
        } else {
          await cancel();
        }
      }
    });
  }

  /// Stops recording and turns the speech into text ([VoiceState.transcript]).
  Future<void> finish() async {
    if (state.phase != VoicePhase.recording) return;
    _timer?.cancel();
    _levelTimer?.cancel();
    state = state.copyWith(phase: VoicePhase.transcribing);
    try {
      final Uint8List? wav = await _capture?.stop();
      if (_disposed) return;
      if (wav == null || wav.length < _minWavBytes) {
        state = state.copyWith(
          phase: VoicePhase.idle,
          error: 'রেকর্ডিং খুব ছোট ছিল। আবার চেষ্টা করুন।',
        );
        return;
      }
      var text = await ref.read(voiceRepositoryProvider).transcribe(wav);
      if (_disposed) return;
      if (_autoStop) {
        // Hands-free: the first word is the wake word itself, it is not part of the command.
        text = stripWakeWord(text);
        if (text.isEmpty) {
          state = state.copyWith(
            phase: VoicePhase.idle,
            error: 'কোনো নির্দেশ শোনা যায়নি। "Evox" বলে আবার বলুন।',
          );
          return;
        }
      }
      state = state.copyWith(phase: VoicePhase.idle, transcript: text);
    } on AppException catch (e) {
      if (_disposed) return;
      state = state.copyWith(phase: VoicePhase.idle, error: e.message);
      if (e.isAuthProblem) {
        await ref.read(authControllerProvider.notifier).sessionEnded(e.message);
      }
    } catch (_) {
      if (_disposed) return;
      state = state.copyWith(
        phase: VoicePhase.idle,
        error: 'রেকর্ডিং পাঠানো যায়নি। আবার চেষ্টা করুন।',
      );
    }
  }

  Future<void> cancel() async {
    if (_disposed || state.phase != VoicePhase.recording) return;
    _timer?.cancel();
    _levelTimer?.cancel();
    await _capture?.cancel();
    if (_disposed) return;
    state = state.copyWith(phase: VoicePhase.idle, seconds: 0);
  }

  /// The chat page calls this after it took the transcript.
  void consumeTranscript() => state = state.copyWith(clearTranscript: true);

  void clearError() => state = state.copyWith(clearError: true);

  void setSpeakReplies(bool on) {
    state = state.copyWith(speakReplies: on);
    if (!on) stopSpeaking();
  }

  Future<void> speak(String text) async {
    final speaker = ref.read(speakerProvider);
    speaker.onDone = () {
      if (!_disposed) state = state.copyWith(speaking: false);
    };
    state = state.copyWith(speaking: true);
    final problem = await speaker.speak(text);
    if (_disposed) return;
    if (problem != null) {
      state = state.copyWith(speaking: false, error: problem);
    }
  }

  Future<void> stopSpeaking() async {
    if (_disposed || !state.speaking) return;
    await ref.read(speakerProvider).stop();
    if (_disposed) return;
    state = state.copyWith(speaking: false);
  }
}

final voiceControllerProvider =
    NotifierProvider<VoiceController, VoiceState>(VoiceController.new);
