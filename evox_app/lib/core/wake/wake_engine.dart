import 'dart:io';

import 'package:flutter/services.dart';
import 'package:porcupine_flutter/porcupine_error.dart';
import 'package:porcupine_flutter/porcupine_manager.dart';

/// The result of starting the listener.
class WakeStart {
  const WakeStart({this.custom = false, this.problem});

  /// True when the custom "Evox" word file was used (false = the test word).
  final bool custom;

  /// A message for the user when listening could not start.
  final String? problem;
}

/// Listens to the microphone for the wake word, on the phone, without internet
/// (the audio never leaves the phone). Behind an interface so tests use a fake.
abstract class WakeEngine {
  Future<WakeStart> start({
    required void Function() onWake,
    required void Function(String message) onError,
  });

  /// Stops listening and frees the microphone (needed before recording a command).
  Future<void> stop();
}

/// Picovoice Porcupine. The word "Evox" is a small model file you train for free on
/// console.picovoice.ai and put in `evox_app/assets/wake/evox_android.ppn`.
/// Until that file exists, the built-in test word "Porcupine" is used.
class PorcupineWakeEngine implements WakeEngine {
  PorcupineWakeEngine(this.accessKey);

  final String accessKey;
  PorcupineManager? _manager;

  static const assetPath = 'assets/wake/evox_android.ppn';

  /// Copies the bundled model file to a real file (Porcupine needs a file path).
  Future<String?> _customKeywordPath() async {
    try {
      final data = await rootBundle.load(assetPath);
      final file = File('${Directory.systemTemp.path}/evox_wake.ppn');
      await file.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true,
      );
      return file.path;
    } catch (_) {
      return null; // the file was not added to the app
    }
  }

  @override
  Future<WakeStart> start({
    required void Function() onWake,
    required void Function(String message) onError,
  }) async {
    await stop();
    try {
      final path = await _customKeywordPath();
      void onKeyword(int index) => onWake();
      if (path != null) {
        _manager = await PorcupineManager.fromKeywordPaths(
          accessKey,
          [path],
          onKeyword,
          errorCallback: (PorcupineException e) => onError('${e.message}'),
        );
      } else {
        _manager = await PorcupineManager.fromBuiltInKeywords(
          accessKey,
          [BuiltInKeyword.PORCUPINE],
          onKeyword,
        );
      }
      await _manager!.start();
      return WakeStart(custom: path != null);
    } on PorcupineException catch (e) {
      await stop();
      return WakeStart(problem: '${e.message}');
    } catch (_) {
      await stop();
      return const WakeStart(problem: 'শব্দ শোনা চালু করা যায়নি।');
    }
  }

  @override
  Future<void> stop() async {
    final manager = _manager;
    _manager = null;
    if (manager == null) return;
    try {
      await manager.stop();
    } catch (_) {}
    try {
      await manager.delete();
    } catch (_) {}
  }
}
