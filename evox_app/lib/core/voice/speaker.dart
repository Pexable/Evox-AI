import 'package:flutter_tts/flutter_tts.dart';

import 'speech_text.dart';

/// Reads text aloud with the phone's own voice engine.
abstract class Speaker {
  /// Starts speaking. Returns a message for the user when it could not
  /// (e.g. no Bangla voice installed), otherwise null.
  Future<String?> speak(String text);

  Future<void> stop();

  /// Called when speaking finishes or is stopped.
  set onDone(void Function()? callback);
}

class FlutterTtsSpeaker implements Speaker {
  FlutterTts? _tts;
  void Function()? _onDone;

  FlutterTts get _engine {
    final existing = _tts;
    if (existing != null) return existing;
    final tts = FlutterTts();
    tts.setCompletionHandler(() => _onDone?.call());
    tts.setCancelHandler(() => _onDone?.call());
    tts.setErrorHandler((_) => _onDone?.call());
    return _tts = tts;
  }

  @override
  set onDone(void Function()? callback) => _onDone = callback;

  Future<String?> _pickLanguage(bool bangla) async {
    final candidates = bangla ? ['bn-BD', 'bn-IN'] : ['en-US', 'en-GB'];
    for (final lang in candidates) {
      final ok = await _engine.isLanguageAvailable(lang);
      if (ok == true || ok == 1) return lang;
    }
    return null;
  }

  @override
  Future<String?> speak(String text) async {
    final clean = speechText(text);
    if (clean.isEmpty) return null;
    final bangla = hasBangla(clean);
    try {
      final lang = await _pickLanguage(bangla);
      if (lang == null) {
        return bangla
            ? 'ফোনে বাংলা ভয়েস নেই। ফোনের Settings → Text-to-speech → Google-এ গিয়ে বাংলা ভয়েস ডাউনলোড করুন।'
            : 'No English voice found on this phone.';
      }
      await _engine.setLanguage(lang);
      await _engine.setSpeechRate(0.45);
      await _engine.setPitch(1.0);
      await _engine.speak(clean); // a new text replaces the one being read
      return null;
    } catch (_) {
      return 'উত্তর পড়ে শোনাতে পারিনি।';
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _tts?.stop();
    } catch (_) {}
  }
}
