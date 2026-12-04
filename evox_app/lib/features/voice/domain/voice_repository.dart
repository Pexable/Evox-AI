import 'dart:typed_data';

abstract class VoiceRepository {
  /// Sends a WAV recording to the server and returns what was said.
  /// Throws AppException (e.g. `no_speech`) when nothing could be understood.
  Future<String> transcribe(Uint8List wav);
}
