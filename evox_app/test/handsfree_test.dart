import 'dart:typed_data';

import 'package:evox_app/core/providers.dart';
import 'package:evox_app/core/voice/audio_capture.dart';
import 'package:evox_app/core/voice/speaker.dart';
import 'package:evox_app/core/wake/handsfree_service.dart';
import 'package:evox_app/core/wake/wake_engine.dart';
import 'package:evox_app/features/auth/domain/app_user.dart';
import 'package:evox_app/features/auth/domain/auth_repository.dart';
import 'package:evox_app/features/handsfree/presentation/handsfree_controller.dart';
import 'package:evox_app/features/voice/domain/voice_repository.dart';
import 'package:evox_app/features/voice/presentation/voice_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Engine implements WakeEngine {
  int starts = 0, stops = 0;
  void Function()? wake;

  @override
  Future<WakeStart> start({
    required void Function() onWake,
    required void Function(String message) onError,
  }) async {
    starts++;
    wake = onWake;
    return const WakeStart();
  }

  @override
  Future<void> stop() async => stops++;
}

class _Service implements HandsFreeService {
  int starts = 0, stops = 0, fronts = 0;

  @override
  Future<String?> prepare({bool askOverlay = true}) async => null;

  String? startProblem;

  @override
  Future<String?> start() async {
    starts++;
    return startProblem;
  }

  @override
  Future<void> stop() async => stops++;

  @override
  Future<void> bringToFront() async => fronts++;
}

class _Capture implements AudioCapture {
  bool recording = false;

  @override
  Future<bool> ensurePermission() async => true;

  @override
  Future<double?> level() async => -10; // always loud: never auto-stops in tests

  @override
  Future<bool> start() async => recording = true;

  @override
  Future<Uint8List?> stop() async {
    recording = false;
    return Uint8List(40000);
  }

  @override
  Future<void> cancel() async => recording = false;

  @override
  Future<void> dispose() async {}
}

class _Speaker implements Speaker {
  @override
  set onDone(void Function()? callback) {}

  @override
  Future<String?> speak(String text) async => null;

  @override
  Future<void> stop() async {}
}

class _SignedOut implements AuthRepository {
  @override
  Future<AppUser?> restoreSession() async => null;

  @override
  Future<AppUser> login(String email, String password) => throw UnimplementedError();

  @override
  Future<AppUser> register(String email, String password) => throw UnimplementedError();

  @override
  Future<void> logout() async {}
}

class _Voice implements VoiceRepository {
  @override
  Future<String> transcribe(Uint8List wav) async => 'hello';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Engine engine;
  late _Service service;
  late _Capture capture;

  ProviderContainer make() {
    engine = _Engine();
    service = _Service();
    capture = _Capture();
    final c = ProviderContainer(overrides: [
      initialServerUrlProvider.overrideWithValue('http://localhost:8000'),
      wakeEngineFactoryProvider.overrideWithValue(() => engine),
      handsFreeServiceProvider.overrideWithValue(service),
      audioCaptureProvider.overrideWithValue(capture),
      voiceRepositoryProvider.overrideWithValue(_Voice()),
      speakerProvider.overrideWithValue(_Speaker()),
      handsFreeAckProvider.overrideWithValue(false),
      authRepositoryProvider.overrideWithValue(_SignedOut()),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  test('wake word spellings are recognised', () {
    expect(heardWakeWord('Evox'), isTrue);
    expect(heardWakeWord('hey e-vox open youtube'), isTrue);
    expect(heardWakeWord('ইভক্স'), isTrue);
    expect(heardWakeWord('hello there'), isFalse);
    expect(heardWakeWord(''), isFalse);
  });

  test('stop phrases end a conversation', () {
    expect(isStopPhrase('ধন্যবাদ'), isTrue);
    expect(isStopPhrase('ok thanks'), isTrue);
    expect(isStopPhrase('রবিনকে কল দাও'), isFalse);
  });

  test('the wake word is removed from the start of a command', () {
    expect(stripWakeWord('Evox, call Rabin'), 'call Rabin');
    expect(stripWakeWord('hey evox play a song'), 'play a song');
    expect(stripWakeWord('ইভক্স রবিনকে কল দাও'), 'রবিনকে কল দাও');
    expect(stripWakeWord('call evox now'), 'call evox now');
    expect(stripWakeWord('Evox'), '');
  });

  test('a service problem keeps hands-free off and shows the error', () async {
    final c = make();
    service.startProblem = 'service failed';
    await c.read(handsFreeControllerProvider.notifier).enable();
    final s = c.read(handsFreeControllerProvider);
    expect(s.phase, HandsFreePhase.off);
    expect(s.error, 'service failed');
    expect(engine.starts, 0);
  });

  test('enable starts the service and the engine', () async {
    final c = make();
    await c.read(handsFreeControllerProvider.notifier).enable();
    expect(c.read(handsFreeControllerProvider).phase, HandsFreePhase.listening);
    expect(service.starts, 1);
    expect(engine.starts, 1);
  });

  test('the wake word stops the engine and starts recording', () async {
    final c = make();
    c.listen(voiceControllerProvider, (_, __) {}); // keep it alive
    final ctl = c.read(handsFreeControllerProvider.notifier);
    await ctl.enable();
    engine.wake!();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(engine.stops, greaterThanOrEqualTo(1));
    expect(service.fronts, 1);
    expect(c.read(handsFreeControllerProvider).phase, HandsFreePhase.capturing);
    expect(capture.recording, isTrue);
    expect(c.read(voiceControllerProvider).phase, VoicePhase.recording);
  });

  test('disable stops the engine and the service', () async {
    final c = make();
    final ctl = c.read(handsFreeControllerProvider.notifier);
    await ctl.enable();
    await ctl.disable();
    expect(c.read(handsFreeControllerProvider).phase, HandsFreePhase.off);
    expect(engine.stops, greaterThanOrEqualTo(1));
    expect(service.stops, 1);
  });
}
