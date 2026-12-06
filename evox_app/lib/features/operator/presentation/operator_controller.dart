import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/operator/screen_operator.dart';
import '../../../core/providers.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/operator_repository.dart';

enum OperatorPhase { idle, running, needsConfirm, needsUser, done, failed, stopped }

class OperatorState {
  const OperatorState({
    this.phase = OperatorPhase.idle,
    this.goal = '',
    this.log = const [],
    this.prompt = '',
    this.step = 0,
  });

  final OperatorPhase phase;
  final String goal;

  /// What EVOX did, in order, for the user to read.
  final List<String> log;

  /// The question or the confirmation text shown to the user.
  final String prompt;
  final int step;

  bool get busy => phase == OperatorPhase.running;

  OperatorState copyWith({
    OperatorPhase? phase,
    String? goal,
    List<String>? log,
    String? prompt,
    int? step,
  }) =>
      OperatorState(
        phase: phase ?? this.phase,
        goal: goal ?? this.goal,
        log: log ?? this.log,
        prompt: prompt ?? this.prompt,
        step: step ?? this.step,
      );
}

/// Runs one task: look at the screen -> ask the server for ONE action -> do it -> repeat.
/// It stops for the user at questions, secret fields and consequential taps (submit, pay ...).
final operatorControllerProvider =
    NotifierProvider<OperatorController, OperatorState>(OperatorController.new);

class OperatorController extends Notifier<OperatorState> {
  static const maxSteps = 25;

  /// Time for the screen to settle after an action. Tests set it to zero.
  static Duration settle = const Duration(milliseconds: 1400);

  final _history = <String>[];
  OperatorPlan? _pending;
  bool _stop = false;
  int _retries = 0;

  @override
  OperatorState build() => const OperatorState();

  void _log(String line, {OperatorPhase? phase, String? prompt}) {
    state = state.copyWith(
      log: [...state.log, line],
      phase: phase,
      prompt: prompt,
    );
  }

  Future<void> start(String goal) async {
    final text = goal.trim();
    if (text.isEmpty || state.busy) return;
    final screen = ref.read(screenOperatorProvider);
    if (!await screen.isEnabled()) {
      state = OperatorState(
        phase: OperatorPhase.failed,
        goal: text,
        log: const ['EVOX Operator চালু নেই। আগে Accessibility-তে অনুমতি দিন।'],
      );
      return;
    }
    _history.clear();
    _pending = null;
    _stop = false;
    _retries = 0;
    state = OperatorState(phase: OperatorPhase.running, goal: text);
    await screen.setOperating(true);
    // EVOX's own screen is in front: go to the home screen so the next screen is the real app.
    await screen.home();
    await Future<void>.delayed(settle);
    await _loop();
  }

  /// The user pressed "Stop".
  Future<void> stop() async {
    _stop = true;
    if (!state.busy) await _finish(OperatorPhase.stopped, 'বন্ধ করা হয়েছে।');
  }

  /// The user answered a confirmation: run the held action or cancel the task.
  Future<void> confirm(bool yes) async {
    final plan = _pending;
    if (state.phase != OperatorPhase.needsConfirm || plan == null) return;
    _pending = null;
    if (!yes) {
      await _finish(OperatorPhase.stopped, 'আপনি অনুমতি দেননি, তাই বন্ধ করলাম।');
      return;
    }
    state = state.copyWith(phase: OperatorPhase.running, prompt: '');
    final screen = ref.read(screenOperatorProvider);
    await screen.setOperating(true);
    // Back to the app the user was in, then tap the same button on a FRESH look at the screen.
    await screen.moveToBack();
    await Future<void>.delayed(settle);
    final snap = await screen.snapshot();
    ScreenNode? match;
    for (final n in snap.nodes) {
      if (plan.label.isNotEmpty && n.click && (n.text == plan.label || n.desc == plan.label)) {
        match = n;
        break;
      }
    }
    if (match == null) {
      _history.add('User approved "${plan.label}" but the button is not on the screen now.');
      _log('বোতামটা আর স্ক্রিনে পাচ্ছি না, আবার দেখছি।');
    } else {
      final ok = await screen.click(match.id);
      _history.add('click "${plan.label}" (user approved): ${ok ? 'ok' : 'FAILED'}');
      await Future<void>.delayed(settle);
    }
    await _loop();
  }

  /// The user did what EVOX asked (typed a secret himself, or answered a question).
  Future<void> resume({String? answer}) async {
    if (state.phase != OperatorPhase.needsUser) return;
    if (answer != null && answer.trim().isNotEmpty) {
      _history.add('User answered: ${answer.trim()}');
    } else {
      _history.add('User did the requested step himself.');
    }
    state = state.copyWith(phase: OperatorPhase.running, prompt: '');
    await ref.read(screenOperatorProvider).setOperating(true);
    await _loop();
  }

  Future<void> _loop() async {
    final screen = ref.read(screenOperatorProvider);
    try {
      while (true) {
        if (_stop || await screen.stopRequested()) {
          await _finish(OperatorPhase.stopped, 'বন্ধ করা হয়েছে।');
          return;
        }
        if (state.step >= maxSteps) {
          await _finish(OperatorPhase.failed, 'অনেক ধাপ হয়ে গেছে, তাই থামলাম।');
          return;
        }
        final snap = await screen.snapshot();
        final plan = await ref.read(operatorRepositoryProvider).step(
              goal: state.goal,
              step: state.step,
              screen: snap,
              history: List.of(_history),
            );
        state = state.copyWith(step: state.step + 1);
        if (plan.say.isNotEmpty) _log(plan.say);

        switch (plan.type) {
          case 'done':
            await _finish(OperatorPhase.done, plan.message.isEmpty ? 'কাজ শেষ।' : plan.message);
            return;
          case 'fail':
            await _finish(OperatorPhase.failed, plan.message.isEmpty ? 'কাজটা করা গেল না।' : plan.message);
            return;
          case 'ask_user':
            await _pause(OperatorPhase.needsUser, plan.question);
            return;
          case 'retry':
            // The AI picked something that is not on the screen: look again, do not give up at once.
            _retries++;
            if (_retries > 3) {
              await _finish(
                OperatorPhase.failed,
                'স্ক্রিনে জিনিসটা খুঁজে পেলাম না (${snap.nodes.length}টি উপাদান দেখেছি, অ্যাপ: ${snap.package})।',
              );
              return;
            }
            _history.add('INVALID: ${plan.message}. Use only ids from the SCREEN list; '
                'otherwise scroll, wait or ask the user.');
            _log('স্ক্রিনে ${snap.nodes.length}টি উপাদান দেখলাম, ঠিক বোতামটা পাইনি। আবার দেখছি।');
            await Future<void>.delayed(settle);
            continue;
        }
        if (plan.needsConfirm) {
          _pending = plan;
          await _pause(OperatorPhase.needsConfirm, 'এই ধাপে আপনার অনুমতি লাগবে: ${plan.say}');
          return;
        }
        _retries = 0;
        await _execute(plan);
      }
    } on AppException catch (e) {
      if (e.isAuthProblem) {
        await ref.read(authControllerProvider.notifier).sessionEnded(e.message);
      }
      await _finish(OperatorPhase.failed, e.message);
    } catch (e) {
      await _finish(OperatorPhase.failed, 'কাজ থেমে গেছে: $e');
    }
  }

  /// Brings EVOX to the front and waits for the user.
  Future<void> _pause(OperatorPhase phase, String prompt) async {
    final screen = ref.read(screenOperatorProvider);
    await screen.setOperating(false);
    await screen.bringToFront();
    state = state.copyWith(phase: phase, prompt: prompt);
  }

  Future<void> _execute(OperatorPlan plan) async {
    final screen = ref.read(screenOperatorProvider);
    bool ok = true;
    switch (plan.type) {
      case 'click':
        ok = await screen.click(plan.id);
      case 'type':
        ok = await screen.setText(plan.id, plan.text);
      case 'scroll':
        ok = await screen.scroll(plan.id, down: plan.down);
      case 'back':
        ok = await screen.back();
      case 'home':
        ok = await screen.home();
      case 'open_url':
        ok = await ref.read(urlOpenerProvider).open(Uri.parse(plan.url));
      case 'wait':
        break;
      default:
        ok = false;
    }
    _history.add('${plan.type}${plan.type == 'open_url' ? ' ${plan.url}' : ''}'
        '${plan.id >= 0 && plan.type != 'open_url' ? ' #${plan.id}' : ''}: ${ok ? 'ok' : 'FAILED'}');
    if (!ok) _log('এই ধাপটা কাজ করেনি, অন্যভাবে চেষ্টা করছি।');
    // A web page needs longer to load than a button tap.
    await Future<void>.delayed(plan.type == 'open_url' ? settle * 3 : settle);
  }

  Future<void> _finish(OperatorPhase phase, String message) async {
    _pending = null;
    try {
      final screen = ref.read(screenOperatorProvider);
      await screen.setOperating(false);
      await screen.bringToFront();
    } catch (_) {}
    _log(message, phase: phase, prompt: '');
  }

  void reset() {
    if (state.busy) return;
    state = const OperatorState();
  }
}
