import 'dart:async';

import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// The result of starting the listener.
class WakeStart {
  const WakeStart({this.problem});

  /// A message for the user when listening could not start.
  final String? problem;
}

/// Listens to the microphone for the wake word "Evox". Behind an interface so tests use a fake.
abstract class WakeEngine {
  Future<WakeStart> start({
    required void Function() onWake,
    required void Function(String message) onError,
  });

  /// Stops listening and frees the microphone (needed before recording a command).
  Future<void> stop();
}

/// True when [heard] (a phrase from the phone's speech recognizer) contains the wake word.
/// Recognizers spell "Evox" in many ways, so a list of spellings (English and Bangla) is accepted.
bool heardWakeWord(String heard) {
  final text = heard.toLowerCase().replaceAll(RegExp(r'[\s\-_.,!?।]'), '');
  if (text.isEmpty) return false;
  for (final w in _wakeSpellings) {
    if (text.contains(w)) return true;
  }
  return false;
}

const _wakeSpellings = <String>[
  'evox', 'evoks', 'evocs', 'evoxx', 'eevox', 'ivox', 'ivoks', 'ebox', 'evax',
  'এভক্স', 'এভক্ষ', 'এভোক্স', 'ইভক্স', 'ইভক্ষ', 'ইভোক্স', 'ইভোক্ষ', 'ইভক্সি', 'ইভকস', 'এভকস', 'ইভক্',
];

/// Uses the phone's own speech recognizer (free, no account, no key; works with English and
/// Bangla). It listens in short rounds and restarts by itself. The phone may need internet
/// and some phones make a small sound at each restart.
class SpeechWakeEngine implements WakeEngine {
  SpeechWakeEngine([SpeechToText? speech]) : _speech = speech ?? SpeechToText();

  final SpeechToText _speech;
  bool _running = false;
  bool _fired = false;
  int _round = 0;
  List<String?> _locales = const [null];
  Timer? _restart;
  void Function()? _onWake;
  void Function(String message)? _onError;

  static const roundLength = Duration(seconds: 50);
  static const pause = Duration(seconds: 10);
  static const restartDelay = Duration(milliseconds: 600);

  @override
  Future<WakeStart> start({
    required void Function() onWake,
    required void Function(String message) onError,
  }) async {
    _onWake = onWake;
    _onError = onError;
    _fired = false;
    bool ok;
    try {
      ok = await _speech.initialize(onError: _handleError, onStatus: _handleStatus);
    } catch (e) {
      return WakeStart(problem: 'স্পিচ রিকগনিশন চালু করা যায়নি: $e');
    }
    if (!ok) {
      return const WakeStart(
        problem: 'এই ফোনে স্পিচ রিকগনিশন পাওয়া যাচ্ছে না বা মাইক্রোফোনের অনুমতি নেই। '
            'Settings → Apps → Default apps → Voice input এ Google চালু আছে কিনা দেখুন।',
      );
    }
    _locales = await _pickLocales();
    _running = true;
    _round = 0;
    _listenRound();
    return const WakeStart();
  }

  /// English first (best for the word "Evox"); Bangla as a second try on alternate rounds.
  Future<List<String?>> _pickLocales() async {
    try {
      final all = await _speech.locales();
      String? find(bool Function(String id) test) {
        for (final l in all) {
          if (test(l.localeId.toLowerCase().replaceAll('-', '_'))) return l.localeId;
        }
        return null;
      }

      final en = find((id) => id.startsWith('en_us')) ?? find((id) => id.startsWith('en'));
      final bn = find((id) => id.startsWith('bn'));
      final list = <String?>[if (en != null) en, if (bn != null) bn];
      return list.isEmpty ? const [null] : list;
    } catch (_) {
      return const [null];
    }
  }

  void _listenRound() {
    if (!_running) return;
    final locale = _locales[_round % _locales.length];
    _round++;
    try {
      _speech.listen(
        onResult: _handleResult,
        localeId: locale,
        listenFor: roundLength,
        pauseFor: pause,
        listenOptions: SpeechListenOptions(
          partialResults: true,
          cancelOnError: false,
          listenMode: ListenMode.dictation,
        ),
      );
    } catch (_) {
      _scheduleRestart();
    }
  }

  void _handleResult(SpeechRecognitionResult result) {
    if (!_running || _fired) return;
    if (heardWakeWord(result.recognizedWords)) {
      _fired = true;
      _running = false;
      _restart?.cancel();
      // Stop first so the microphone is free, then tell the app.
      _speech.cancel().whenComplete(() => _onWake?.call());
    }
  }

  void _handleStatus(String status) {
    if (_running && (status == 'done' || status == 'notListening')) _scheduleRestart();
  }

  void _handleError(SpeechRecognitionError error) {
    if (!_running) return;
    final id = error.errorMsg;
    if (id == 'error_permission' || id == 'error_insufficient_permissions') {
      _running = false;
      _onError?.call('মাইক্রোফোনের অনুমতি নেই।');
      return;
    }
    // "no match", "speech timeout", "busy", "network" are normal: just try again.
    _scheduleRestart();
  }

  void _scheduleRestart() {
    if (!_running) return;
    _restart?.cancel();
    _restart = Timer(restartDelay, () {
      if (!_running) return;
      if (_speech.isListening) return;
      _listenRound();
    });
  }

  @override
  Future<void> stop() async {
    _running = false;
    _restart?.cancel();
    try {
      await _speech.cancel();
    } catch (_) {}
  }
}
