import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/navigation.dart';
import '../../../core/providers.dart';
import '../../../core/wake/handsfree_service.dart';
import '../../../core/wake/wake_engine.dart';
import '../../chat/presentation/chat_page.dart';
import '../../voice/presentation/voice_controller.dart';

typedef WakeEngineFactory = WakeEngine Function();

final wakeEngineFactoryProvider = Provider<WakeEngineFactory>(
  (ref) => () => SpeechWakeEngine(),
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

/// Hands-free mode: a background service keeps EVOX alive, the wake word engine listens on the
/// phone, and when it hears "Evox" the app comes to the front, records ONE command (it stops
/// by itself when you stop talking), sends it like a normal chat message, then listens again.
class HandsFreeController extends Notifier<HandsFreeState> {
  WakeEngine? _engine;
  Timer? _resume;
  bool _disposed = false;

  /// Time for the app to come to the front before the microphone is used.
  static const settle = Duration(milliseconds: 400);
  static const resumeDelay = Duration(milliseconds: 1500);

  @override
  HandsFreeState build() {
    ref.onDispose(() {
      _disposed = true;
      _resume?.cancel();
      _engine?.stop();
    });
    // When the command has been recorded and sent, listen for the wake word again.
    ref.listen(voiceControllerProvider, (previous, next) {
      if (state.phase != HandsFreePhase.capturing) return;
      final wasBusy = previous != null && previous.phase != VoicePhase.idle;
      if (wasBusy && next.phase == VoicePhase.idle) _scheduleResume();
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
      // The settings screen was opened. Starting a microphone service from the background
      // is not allowed, so the user comes back and taps again.
      state = state.copyWith(phase: HandsFreePhase.off, note: missing);
      return;
    }
    final serviceProblem = await service.start();
    if (_disposed) return;
    if (serviceProblem != null) {
      state = state.copyWith(phase: HandsFreePhase.off, error: serviceProblem);
      return;
    }
    if (!await _startEngine()) {
      await service.stop();
      if (!_disposed) state = state.copyWith(phase: HandsFreePhase.off);
      return;
    }
    if (_disposed) return;
    state = state.copyWith(phase: HandsFreePhase.listening);
  }

  Future<void> disable() async {
    _resume?.cancel();
    final engine = _engine;
    _engine = null;
    await engine?.stop();
    await ref.read(handsFreeServiceProvider).stop();
    if (_disposed) return;
    state = state.copyWith(phase: HandsFreePhase.off);
  }

  Future<bool> _startEngine() async {
    final engine = ref.read(wakeEngineFactoryProvider)();
    _engine = engine;
    final result = await engine.start(
      onWake: _onWake,
      onError: (message) {
        if (!_disposed) state = state.copyWith(error: message);
      },
    );
    if (_disposed) return false;
    if (result.problem != null) {
      state = state.copyWith(error: result.problem);
      return false;
    }
    return true;
  }

  Future<void> _onWake() async {
    if (state.phase != HandsFreePhase.listening) return;
    state = state.copyWith(phase: HandsFreePhase.capturing);
    await _engine?.stop(); // free the microphone for the command
    HapticFeedback.mediumImpact();
    await ref.read(handsFreeServiceProvider).bringToFront();
    final navigator = rootNavigatorKey.currentState;
    if (!ChatPage.isOpen && navigator != null) {
      await Future<void>.delayed(settle);
      navigator.push(MaterialPageRoute<void>(builder: (_) => const ChatPage()));
      await Future<void>.delayed(settle);
    }
    if (_disposed) return;
    final voice = ref.read(voiceControllerProvider.notifier);
    voice.setSpeakReplies(true); // hands-free: the answer is read aloud
    await voice.start(autoStop: true);
    if (_disposed) return;
    if (ref.read(voiceControllerProvider).phase != VoicePhase.recording) {
      _scheduleResume(); // the microphone could not start: go back to listening
    }
  }

  void _scheduleResume() {
    _resume?.cancel();
    _resume = Timer(resumeDelay, _resumeListening);
  }

  Future<void> _resumeListening() async {
    if (_disposed || state.phase != HandsFreePhase.capturing) return;
    if (ref.read(voiceControllerProvider).speaking) {
      _scheduleResume(); // wait until the answer has been read aloud
      return;
    }
    if (!await _startEngine()) {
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
