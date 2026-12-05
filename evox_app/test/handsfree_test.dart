import 'dart:typed_data';

import 'package:evox_app/core/providers.dart';
import 'package:evox_app/core/storage/token_storage.dart';
import 'package:evox_app/core/voice/audio_capture.dart';
import 'package:evox_app/core/wake/handsfree_service.dart';
import 'package:evox_app/core/wake/wake_engine.dart';
import 'package:evox_app/features/handsfree/presentation/handsfree_controller.dart';
import 'package:evox_app/features/voice/domain/voice_repository.dart';
import 'package:evox_app/features/voice/presentation/voice_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Storage extends TokenStorage {
  _Storage(this.key);
  String? key;

  @override
  Future<String?> get wakeAccessKey async => key;

  @override
  Future<void> saveWakeAccessKey(String k) async => key = k;

  @override
  Future<void> clearWakeAccessKey() async => key = null;
}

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
    return const WakeStart(custom: true);
  }

  @override
  Future<void> stop() async => stops++;
}

class _Service implements HandsFreeService {
  int starts = 0, stops = 0, fronts = 0;

  @override
  Future<String?> prepare({bool askOverlay = true}) async => null;

  @override
  Future<String?> start() async {
    starts++;
    return null;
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

class _Voice implements VoiceRepository {
  @override
  Future<String> transcribe(Uint8List wav) async => 'hello';
}

void main() {
  late _Engine engine;
  late _Service service;
  late _Capture capture;

  ProviderContainer make(String? key) {
    engine = _Engine();
    service = _Service();
    capture = _Capture();
    final c = ProviderContainer(overrides: [
      tokenStorageProvider.overrideWithValue(_Storage(key)),
      wakeEngineFactoryProvider.overrideWithValue((_) => engine),
      handsFreeServiceProvider.overrideWithValue(service),
      audioCaptureProvider.overrideWithValue(capture),
      voiceRepositoryProvider.overrideWithValue(_Voice()),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  test('enable without an AccessKey shows an error and starts nothing', () async {
    final c = make(null);
    await c.read(handsFreeControllerProvider.notifier).enable();
    final s = c.read(handsFreeControllerProvider);
    expect(s.phase, HandsFreePhase.off);
    expect(s.error, isNotNull);
    expect(service.starts, 0);
    expect(engine.starts, 0);
  });

  test('a too-short AccessKey is refused', () async {
    final c = make(null);
    await c.read(handsFreeControllerProvider.notifier).saveKey('abc');
    expect(c.read(handsFreeControllerProvider).hasKey, isFalse);
  });

  test('enable with a key starts the service and the engine', () async {
    final c = make('k' * 40);
    await c.read(handsFreeControllerProvider.notifier).enable();
    expect(c.read(handsFreeControllerProvider).phase, HandsFreePhase.listening);
    expect(service.starts, 1);
    expect(engine.starts, 1);
  });

  test('the wake word stops the engine and starts recording', () async {
    final c = make('k' * 40);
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
    final c = make('k' * 40);
    final ctl = c.read(handsFreeControllerProvider.notifier);
    await ctl.enable();
    await ctl.disable();
    expect(c.read(handsFreeControllerProvider).phase, HandsFreePhase.off);
    expect(engine.stops, greaterThanOrEqualTo(1));
    expect(service.stops, 1);
  });
}
