import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'wake_engine.dart';

/// Real wake-word listener: a tiny model that runs on the phone, with no gaps between
/// rounds, no internet and no beeps. It hears the raw microphone all the time and fires
/// only when it hears "Evox". The model files come from the APK build (assets/kws).
class KwsWakeEngine implements WakeEngine {
  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _sub;
  sherpa.KeywordSpotter? _spotter;
  sherpa.OnlineStream? _stream;
  bool _running = false;

  static const _files = ['encoder.onnx', 'decoder.onnx', 'joiner.onnx', 'tokens.txt', 'keywords.txt'];

  /// Copies the model out of the APK (sherpa needs real files) the first time.
  static Future<String?> _prepareFiles() async {
    try {
      final dir = Directory('${(await getApplicationSupportDirectory()).path}/kws');
      await dir.create(recursive: true);
      for (final name in _files) {
        final target = File('${dir.path}/$name');
        final data = await rootBundle.load('assets/kws/$name');
        final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
        if (!await target.exists() || await target.length() != bytes.length) {
          await target.writeAsBytes(bytes, flush: true);
        }
      }
      return dir.path;
    } catch (_) {
      return null; // model not inside this APK
    }
  }

  @override
  Future<WakeStart> start({
    required void Function() onWake,
    required void Function(String message) onError,
  }) async {
    final dir = await _prepareFiles();
    if (dir == null) {
      return const WakeStart(problem: 'অফলাইন ওয়েক-ওয়ার্ড মডেল এই APK-তে নেই।');
    }
    try {
      sherpa.initBindings();
      final config = sherpa.KeywordSpotterConfig(
        model: sherpa.OnlineModelConfig(
          transducer: sherpa.OnlineTransducerModelConfig(
            encoder: '$dir/encoder.onnx',
            decoder: '$dir/decoder.onnx',
            joiner: '$dir/joiner.onnx',
          ),
          tokens: '$dir/tokens.txt',
          numThreads: 1,
          provider: 'cpu',
          debug: false,
        ),
        keywordsFile: '$dir/keywords.txt',
      );
      _spotter = sherpa.KeywordSpotter(config);
      _stream = _spotter!.createStream();
    } catch (e) {
      await _release();
      return WakeStart(problem: 'অফলাইন ওয়েক-ওয়ার্ড চালু করা যায়নি: $e');
    }

    final recorder = AudioRecorder();
    _recorder = recorder;
    try {
      if (!await recorder.hasPermission()) {
        await _release();
        return const WakeStart(problem: 'মাইক্রোফোনের অনুমতি নেই।');
      }
      final audio = await recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
        ),
      );
      _running = true;
      _sub = audio.listen(
        (chunk) => _feed(chunk, onWake),
        onError: (Object e) => onError('মাইক্রোফোন পড়া যাচ্ছে না: $e'),
      );
    } catch (e) {
      await _release();
      return WakeStart(problem: 'মাইক্রোফোন চালু করা যায়নি: $e');
    }
    return const WakeStart();
  }

  void _feed(Uint8List chunk, void Function() onWake) {
    final spotter = _spotter;
    final stream = _stream;
    if (!_running || spotter == null || stream == null) return;
    final samples = _toFloat(chunk);
    stream.acceptWaveform(samples: samples, sampleRate: 16000);
    while (spotter.isReady(stream)) {
      spotter.decode(stream);
      final keyword = spotter.getResult(stream).keyword;
      if (keyword.isNotEmpty) {
        spotter.reset(stream);
        _running = false;
        // Free the microphone first; the app starts recording the command right after.
        unawaited(_release().whenComplete(onWake));
        return;
      }
    }
  }

  static Float32List _toFloat(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    final count = bytes.length ~/ 2;
    final out = Float32List(count);
    for (var i = 0; i < count; i++) {
      out[i] = data.getInt16(i * 2, Endian.little) / 32768.0;
    }
    return out;
  }

  Future<void> _release() async {
    _running = false;
    await _sub?.cancel();
    _sub = null;
    try {
      await _recorder?.stop();
      await _recorder?.dispose();
    } catch (_) {}
    _recorder = null;
    _stream?.free();
    _stream = null;
    _spotter?.free();
    _spotter = null;
  }

  @override
  Future<void> stop() => _release();
}

/// Uses the offline wake word when the model is in the APK and works; otherwise the phone's
/// speech recognizer, so hands-free never stops working because of the new engine.
class FallbackWakeEngine implements WakeEngine {
  FallbackWakeEngine(this._primary, this._backup);

  final WakeEngine _primary;
  final WakeEngine _backup;
  WakeEngine? _active;

  @override
  Future<WakeStart> start({
    required void Function() onWake,
    required void Function(String message) onError,
  }) async {
    final first = await _primary.start(onWake: onWake, onError: onError);
    if (first.problem == null) {
      _active = _primary;
      return first;
    }
    _active = _backup;
    return _backup.start(onWake: onWake, onError: onError);
  }

  @override
  Future<void> stop() async {
    await _active?.stop();
    _active = null;
  }
}
