import 'dart:convert';
import 'dart:typed_data';

import '../../../core/network/api_client.dart';
import '../domain/voice_repository.dart';

class VoiceRepositoryImpl implements VoiceRepository {
  VoiceRepositoryImpl(this._api);

  final ApiClient _api;

  @override
  Future<String> transcribe(Uint8List wav) async {
    final json = await _api.post(
      '/voice/transcribe',
      data: {'audio_base64': base64Encode(wav), 'mime_type': 'audio/wav'},
    );
    return (json['text'] as String? ?? '').trim();
  }
}
