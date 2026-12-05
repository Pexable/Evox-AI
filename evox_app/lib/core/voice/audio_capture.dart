import 'dart:io';
import 'dart:typed_data';

import 'package:record/record.dart';

/// Records the microphone. Kept behind an interface so tests use a fake.
abstract class AudioCapture {
  /// Asks for the microphone permission when needed. True = granted.
  Future<bool> ensurePermission();

  /// The current loudness in dB (about -60 quiet ... 0 very loud) while recording, or null.
  Future<double?> level();

  /// Starts recording. Returns false when the microphone permission was refused.
  Future<bool> start();

  /// Stops and returns the recording as WAV bytes (16 kHz, mono), or null.
  Future<Uint8List?> stop();

  /// Stops and throws the recording away.
  Future<void> cancel();

  Future<void> dispose();
}

/// 16 kHz mono WAV is what speech recognition works best with, and 1 minute
/// is only about 1.9 MB.
class RecordAudioCapture implements AudioCapture {
  AudioRecorder? _recorder;
  String? _path;

  AudioRecorder get _rec => _recorder ??= AudioRecorder();

  @override
  Future<bool> ensurePermission() => _rec.hasPermission();

  @override
  Future<double?> level() async {
    try {
      final amplitude = await _rec.getAmplitude();
      return amplitude.current;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> start() async {
    if (!await _rec.hasPermission()) return false;
    final path =
        '${Directory.systemTemp.path}/evox_voice_${DateTime.now().millisecondsSinceEpoch}.wav';
    _path = path;
    await _rec.start(
      const RecordConfig(
        encoder: AudioEncoder.wav,
        sampleRate: 16000,
        numChannels: 1,
        noiseSuppress: true,
        echoCancel: true,
        autoGain: true,
      ),
      path: path,
    );
    return true;
  }

  @override
  Future<Uint8List?> stop() async {
    final stopped = await _rec.stop();
    final path = stopped ?? _path;
    _path = null;
    if (path == null) return null;
    final file = File(path);
    try {
      if (!await file.exists()) return null;
      return await file.readAsBytes();
    } finally {
      try {
        await file.delete();
      } catch (_) {}
    }
  }

  @override
  Future<void> cancel() async {
    try {
      await _rec.cancel();
    } catch (_) {}
    _path = null;
  }

  @override
  Future<void> dispose() async {
    await _recorder?.dispose();
    _recorder = null;
  }
}
