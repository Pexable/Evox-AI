import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/navigation.dart';
import '../../../core/providers.dart';
import '../../../core/wake/handsfree_service.dart';
import '../../../core/wake/kws_engine.dart';
import '../../../core/wake/wake_engine.dart';
import '../../chat/presentation/chat_controller.dart';
import '../../chat/presentation/chat_page.dart';
import '../../voice/presentation/voice_controller.dart';

typedef WakeEngineFactory = WakeEngine Function();

final wakeEngineFactoryProvider = Provider<WakeEngineFactory>(
  (ref) => () => FallbackWakeEngine(KwsWakeEngine(), SpeechWakeEngine()),
);

final handsFreeServiceProvider =
    Provider<HandsFreeService>((ref) => ForegroundHandsFreeService());

enum HandsFreePhase { off, starting, listening, capturing }

class HandsFreeState {
  const HandsFreeState({
    this.phase = HandsFreePhase.off,
    this.error,
    this.note,
  });

  final HandsFreePhase phase;
  final String? error;
  final String? note;

  bool get on => phase != HandsFreePhase.off;

  HandsFreeState copyWith({
    HandsFreePhase? phase,
    String? error,
    bool clearError = false,
    String? note,
    bool clearNote = false,
  }) =>
      HandsFreeState(
        phase: phase ?? this.phase,
        error: clearError ? null : (error ?? this.error),
        note: clearNote ? null : (note ?? this.note),
      );
}

/// Whether EVOX says "জি, বলুন" after hearing its name. Tests switch it off.
final handsFreeAckProvider = Provider<bool>((ref) => true);

/// Hands-free mode as a conversation:
///   "Evox" -> "জি, বলুন" -> you speak -> EVOX does it and answers aloud -> it keeps listening for
///   your next sentence (no need to say "Evox" again) -> "ধন্যবাদ"/silence ends the talk and it
///   goes back to waiting for "Evox". Saying "Evox" while EVOX is speaking interrupts the answer.
class HandsFreeController extends Notifier<HandsFreeState> {
  WakeEngine? _engine;
  Timer? _resume;
  bool _disposed = false;

  bool _inTalk = false; // a conversation is running
  bool _awaitingReply = false; // a command was sent, the answer is not finished yet
  bool _sawSending = false;
  bool _endAfterReply = false;
  bool _interrupted = false;
  int _turns = 0;

  static const settle = Duration(milliseconds: 400);
  static const resumeDelay = Duration(milliseconds: 800);
  static const maxTurns = 10;

  @override
  HandsFreeState build() {
    ref.onDispose(() {
      _disposed = true;
      _resume?.cancel();
      _engine?.stop();
    });

    ref.listen(voiceControllerProvider, (previous, next) {
      if (!_inTalk) return;
      final wasBusy = previous != null && previous.phase != VoicePhase.idle;
      if (wasBusy && next.phase == VoicePhase.idle) {
        final text = next.transcript;
        if (text != null && text.trim().isNotEmpty) {
          _awaitingReply = true;
          _sawSending = false;
          _endAfterReply = isStopPhrase(text);
          // Safety: if no answer ever starts, do not wait forever.
          Future<void>.delayed(const Duration(seconds: 25), () {
            if (!_disposed && _inTalk && _awaitingReply && !_sawSending) {
              _awaitingReply = false;
              _afterReply();
            }
          });
        } else {
          _endTalk(); // nothing was said, or the recording failed
        }
      }
      // The answer is being read aloud: "Evox" may interrupt it.
      if (previous != null && !previous.speaking && next.speaking) _listenForInterrupt();
    });

    ref.listen(chatControllerProvider, (previous, next) {
      if (!_inTalk || !_awaitingReply) return;
      if (next.sending) {
        _sawSending = true;
      } else if (_sawSending && previous?.sending == true) {
        _awaitingReply = false;
        _afterReply();
      }
    });
    return const HandsFreeState();
  }

  /// Starts hands-free mode. Must be called while the app is on screen (an Android rule for
  /// microphone services).
  Future<void> enable({bool askOverlay = true}) async {
    if (state.phase != HandsFreePhase.off) return;
    state = state.copyWith(
      phase: HandsFreePhase.starting,
      clearError: true,
      clearNote: true,
    );
    final granted = await ref.read(audioCaptureProvider).ensurePermission();
    if (_disposed) return;
    if (!granted) {
      state = state.copyWith(
        phase: HandsFreePhase.off,
        error: 'মাইক্রোফোনের অনুমতি দরকার। Settings → Apps → EVOX AI → Permissions → Microphone চালু করুন।',
      );
      return;
    }
    final service = ref.read(handsFreeServiceProvider);
    final missing = await service.prepare(askOverlay: askOverlay);
    if (_disposed) return;
    if (missing != null) {
      state = state.copyWith(phase: HandsFreePhase.off, note: missing);
      return;
    }
    final serviceProblem = await service.start();
    if (_disposed) return;
    if (serviceProblem != null) {
      state = state.copyWith(phase: HandsFreePhase.off, error: serviceProblem);
      return;
    }
    if (!await _startEngine(onWake: _onWake)) {
      await service.stop();
      if (!_disposed) state = state.copyWith(phase: HandsFreePhase.off);
      return;
    }
    if (_disposed) return;
    state = state.copyWith(phase: HandsFreePhase.listening);
  }

  Future<void> disable() async {
    _resume?.cancel();
    _inTalk = false;
    _awaitingReply = false;
    await _stopEngine();
    final voice = ref.read(voiceControllerProvider.notifier);
    await voice.cancel();
    await voice.stopSpeaking();
    await ref.read(handsFreeServiceProvider).stop();
    if (_disposed) return;
    state = state.copyWith(phase: HandsFreePhase.off);
  }

  Future<bool> _startEngine({
    required void Function() onWake,
    bool reportProblems = true,
  }) async {
    await _stopEngine();
    final engine = ref.read(wakeEngineFactoryProvider)();
    _engine = engine;
    final result = await engine.start(
      onWake: onWake,
      onError: (message) {
        if (!_disposed && reportProblems) state = state.copyWith(error: message);
      },
    );
    if (_disposed) return false;
    if (result.problem != null) {
      if (reportProblems) state = state.copyWith(error: result.problem);
      _engine = null;
      return false;
    }
    return true;
  }

  Future<void> _stopEngine() async {
    final engine = _engine;
    _engine = null;
    await engine?.stop();
  }

  // ------------------------------------------------------------------ one conversation
  Future<void> _onWake() async {
    if (state.phase != HandsFreePhase.listening) return;
    state = state.copyWith(phase: HandsFreePhase.capturing);
    _inTalk = true;
    _awaitingReply = false;
    _endAfterReply = false;
    _interrupted = false;
    _sawSending = false;
    _turns = 0;
    await _stopEngine(); // free the microphone for the command
    HapticFeedback.mediumImpact();
    await ref.read(handsFreeServiceProvider).bringToFront();
    final navigator = rootNavigatorKey.currentState;
    if (!ChatPage.isOpen && navigator != null) {
      await Future<void>.delayed(settle);
      navigator.push(MaterialPageRoute<void>(builder: (_) => const ChatPage()));
      await Future<void>.delayed(settle);
    }
    if (_disposed) return;
    ref.read(voiceControllerProvider.notifier).setSpeakReplies(true);
    if (ref.read(handsFreeAckProvider)) await _sayAndWait('জি, বলুন');
    await _record();
  }

  /// Speaks a short phrase and waits until it is finished (so the microphone does not hear it).
  Future<void> _sayAndWait(String text) async {
    final voice = ref.read(voiceControllerProvider.notifier);
    await voice.speak(text);
    for (var i = 0; i < 8; i++) {
      if (_disposed || !ref.read(voiceControllerProvider).speaking) return;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  Future<void> _record() async {
    if (_disposed || !_inTalk) return;
    await _stopEngine(); // the microphone must be free for the recording
    if (_disposed || !_inTalk) return;
    _turns++;
    HapticFeedback.lightImpact();
    await ref.read(voiceControllerProvider.notifier).start(autoStop: true);
    if (_disposed) return;
    if (ref.read(voiceControllerProvider).phase != VoicePhase.recording) _endTalk();
  }

  /// The command was answered: wait until the answer is read aloud, then listen again.
  Future<void> _afterReply() async {
    await Future<void>.delayed(const Duration(milliseconds: 600)); // the chat page starts reading
    for (var i = 0; i < 240; i++) {
      if (_disposed || !_inTalk) return;
      if (!ref.read(voiceControllerProvider).speaking) break;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    if (_disposed || !_inTalk) return;
    if (_interrupted) {
      _interrupted = false; // the interruption already started the next recording
      return;
    }
    await _stopEngine();
    if (_endAfterReply || _turns >= maxTurns) {
      _endTalk();
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 300)); // let the echo fade
    await _record();
  }

  /// While EVOX speaks, "Evox" stops it and starts listening to you.
  Future<void> _listenForInterrupt() async {
    if (!_inTalk || !_sawSending || _engine != null) return;
    await _startEngine(onWake: _onInterrupt, reportProblems: false);
  }

  Future<void> _onInterrupt() async {
    if (!_inTalk) return;
    _interrupted = true;
    _awaitingReply = false;
    await _stopEngine();
    await ref.read(voiceControllerProvider.notifier).stopSpeaking();
    await _record();
  }

  /// The conversation is over: go back to waiting for "Evox".
  void _endTalk() {
    _inTalk = false;
    _awaitingReply = false;
    _resume?.cancel();
    _resume = Timer(resumeDelay, _resumeListening);
  }

  Future<void> _resumeListening() async {
    if (_disposed || state.phase != HandsFreePhase.capturing || _inTalk) return;
    if (ref.read(voiceControllerProvider).speaking) {
      _resume = Timer(resumeDelay, _resumeListening); // let the last words finish
      return;
    }
    if (!await _startEngine(onWake: _onWake)) {
      if (_disposed) return;
      await ref.read(handsFreeServiceProvider).stop();
      state = state.copyWith(phase: HandsFreePhase.off);
      return;
    }
    state = state.copyWith(phase: HandsFreePhase.listening);
  }
}

final handsFreeControllerProvider =
    NotifierProvider<HandsFreeController, HandsFreeState>(HandsFreeController.new);
