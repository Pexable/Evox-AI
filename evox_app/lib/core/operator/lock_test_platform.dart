import 'package:flutter/services.dart';

/// The lock-screen test and the PIN vault (the PIN stays on this phone, encrypted).
abstract class LockTestPlatform {
  Future<bool> hasPin();
  Future<bool> savePin(String pin);
  Future<void> deletePin();

  /// False when the service is off or no PIN is saved.
  Future<bool> startTest({int delaySeconds = 20});
  Future<String> log();
}

class MethodChannelLockTest implements LockTestPlatform {
  static const _channel = MethodChannel('evox/operator');

  Future<bool> _bool(String method, [Map<String, Object?>? args]) async =>
      (await _channel.invokeMethod<bool>(method, args)) ?? false;

  @override
  Future<bool> hasPin() => _bool('hasPin');

  @override
  Future<bool> savePin(String pin) => _bool('savePin', {'pin': pin});

  @override
  Future<void> deletePin() async {
    await _bool('deletePin');
  }

  @override
  Future<bool> startTest({int delaySeconds = 20}) async {
    try {
      return await _bool('startUnlockTest', {'delay': delaySeconds});
    } on PlatformException {
      return false; // service off
    }
  }

  @override
  Future<String> log() async {
    try {
      return (await _channel.invokeMethod<String>('unlockLog')) ?? '';
    } on PlatformException {
      return 'Accessibility চালু নেই।';
    }
  }
}
