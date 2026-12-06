import 'package:evox_app/core/agent/device_services.dart';
import 'package:evox_app/core/operator/screen_operator.dart';
import 'package:evox_app/core/providers.dart';
import 'package:evox_app/features/operator/domain/operator_repository.dart';
import 'package:evox_app/features/operator/presentation/operator_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Screen implements ScreenOperator {
  _Screen({this.enabled = true, this.stopAfter});

  final bool enabled;
  final int? stopAfter;
  final calls = <String>[];
  int _snapshots = 0;

  @override
  Future<bool> isEnabled() async => enabled;
  @override
  Future<void> openSettings() async {}
  @override
  Future<void> setOperating(bool on) async => calls.add('operating:$on');
  @override
  Future<bool> stopRequested() async => stopAfter != null && _snapshots >= stopAfter!;
  @override
  Future<ScreenSnapshot> snapshot() async {
    _snapshots++;
    return const ScreenSnapshot(
      package: 'com.android.chrome',
      nodes: [ScreenNode(id: 3, text: 'জমা দিন', kind: 'button', click: true)],
    );
  }

  @override
  Future<bool> click(int id) async {
    calls.add('click:$id');
    return true;
  }

  @override
  Future<bool> setText(int id, String text) async {
    calls.add('type:$id:$text');
    return true;
  }

  @override
  Future<bool> scroll(int id, {required bool down}) async => true;
  @override
  Future<bool> back() async => true;
  @override
  Future<bool> home() async {
    calls.add('home');
    return true;
  }

  @override
  Future<bool> moveToBack() async {
    calls.add('back-to-app');
    return true;
  }

  @override
  Future<bool> bringToFront() async {
    calls.add('front');
    return true;
  }
}

class _Server implements OperatorRepository {
  _Server(this.plans);

  final List<OperatorPlan> plans;
  int calls = 0;

  @override
  Future<OperatorPlan> step({
    required String goal,
    required int step,
    required ScreenSnapshot screen,
    required List<String> history,
  }) async {
    calls++;
    // The last plan repeats, so a script can end with 'done' or loop with 'wait'.
    return plans.length > 1 ? plans.removeAt(0) : plans.first;
  }
}

class _Opener implements UrlOpener {
  final opened = <Uri>[];
  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return true;
  }
}

OperatorPlan _plan(String type, {String say = '', bool confirm = false, Map<String, dynamic>? more}) =>
    OperatorPlan(
      say: say,
      type: type,
      action: {'type': type, ...?more},
      needsConfirm: confirm,
    );

ProviderContainer _container(_Screen screen, _Server server, [_Opener? opener]) {
  OperatorController.settle = Duration.zero;
  final c = ProviderContainer(overrides: [
    screenOperatorProvider.overrideWithValue(screen),
    operatorRepositoryProvider.overrideWithValue(server),
    urlOpenerProvider.overrideWithValue(opener ?? _Opener()),
  ]);
  addTearDown(c.dispose);
  return c;
}

void main() {
  test('does the actions one by one and finishes', () async {
    final screen = _Screen();
    final server = _Server([
      _plan('click', say: 'বোতাম চাপছি', more: {'id': 4}),
      _plan('type', more: {'id': 1, 'text': 'hello'}),
      _plan('done', more: {'message': 'শেষ'}),
    ]);
    final c = _container(screen, server);

    await c.read(operatorControllerProvider.notifier).start('test goal');

    final s = c.read(operatorControllerProvider);
    expect(s.phase, OperatorPhase.done);
    expect(screen.calls, containsAllInOrder(['operating:true', 'home', 'click:4', 'type:1:hello']));
    expect(screen.calls.last, 'front');
    expect(screen.calls.contains('operating:false'), isTrue);
    expect(s.log, contains('বোতাম চাপছি'));
  });

  test('opens a web address with the url opener', () async {
    final opener = _Opener();
    final c = _container(
      _Screen(),
      _Server([_plan('open_url', more: {'url': 'https://example.com/'}), _plan('done')]),
      opener,
    );
    await c.read(operatorControllerProvider.notifier).start('open');
    expect(opener.opened.single.toString(), 'https://example.com/');
  });

  test('a consequential tap waits for the user and only runs after yes', () async {
    final screen = _Screen();
    final c = _container(
      screen,
      _Server([
        _plan('click', say: 'জমা দিন চাপছি', confirm: true, more: {'id': 3, 'label': 'জমা দিন'}),
        _plan('done'),
      ]),
    );
    final ctrl = c.read(operatorControllerProvider.notifier);

    await ctrl.start('submit');
    expect(c.read(operatorControllerProvider).phase, OperatorPhase.needsConfirm);
    expect(screen.calls.contains('click:3'), isFalse);

    await ctrl.confirm(true);
    expect(screen.calls, containsAllInOrder(['back-to-app', 'click:3']));
    expect(c.read(operatorControllerProvider).phase, OperatorPhase.done);
  });

  test('saying no cancels the task and never taps', () async {
    final screen = _Screen();
    final c = _container(
      screen,
      _Server([_plan('click', confirm: true, more: {'id': 3}), _plan('done')]),
    );
    final ctrl = c.read(operatorControllerProvider.notifier);
    await ctrl.start('submit');
    await ctrl.confirm(false);

    expect(c.read(operatorControllerProvider).phase, OperatorPhase.stopped);
    expect(screen.calls.contains('click:3'), isFalse);
  });

  test('ask_user pauses until the user continues', () async {
    final screen = _Screen();
    final c = _container(
      screen,
      _Server([
        _plan('ask_user', more: {'question': 'ওটিপি দিন'}),
        _plan('done'),
      ]),
    );
    final ctrl = c.read(operatorControllerProvider.notifier);
    await ctrl.start('login');

    var s = c.read(operatorControllerProvider);
    expect(s.phase, OperatorPhase.needsUser);
    expect(s.prompt, 'ওটিপি দিন');

    await ctrl.resume();
    expect(c.read(operatorControllerProvider).phase, OperatorPhase.done);
  });

  test('the volume-down emergency stop ends the task before asking the server', () async {
    final screen = _Screen(stopAfter: 0);
    final server = _Server([_plan('click', more: {'id': 1})]);
    final c = _container(screen, server);
    await c.read(operatorControllerProvider.notifier).start('x');

    expect(c.read(operatorControllerProvider).phase, OperatorPhase.stopped);
    expect(server.calls, 0);
  });

  test('without the Accessibility permission nothing starts', () async {
    final server = _Server([_plan('done')]);
    final c = _container(_Screen(enabled: false), server);
    await c.read(operatorControllerProvider.notifier).start('x');

    expect(c.read(operatorControllerProvider).phase, OperatorPhase.failed);
    expect(server.calls, 0);
  });

  test('stops by itself after the maximum number of steps', () async {
    final c = _container(_Screen(), _Server([_plan('wait')]));
    await c.read(operatorControllerProvider.notifier).start('loop forever');

    final s = c.read(operatorControllerProvider);
    expect(s.phase, OperatorPhase.failed);
    expect(s.step, OperatorController.maxSteps);
  });

  test('a wrong node id is retried, not fatal', () async {
    final screen = _Screen();
    final server = _Server([
      _plan('retry', more: {'message': 'node #99 is not on the screen'}),
      _plan('click', more: {'id': 4}),
      _plan('done'),
    ]);
    final c = _container(screen, server);
    await c.read(operatorControllerProvider.notifier).start('x');

    expect(c.read(operatorControllerProvider).phase, OperatorPhase.done);
    expect(screen.calls.contains('click:4'), isTrue);
  });

  test('gives up after repeated wrong ids with a clear reason', () async {
    final c = _container(_Screen(), _Server([_plan('retry', more: {'message': 'x'})]));
    await c.read(operatorControllerProvider.notifier).start('x');

    final s = c.read(operatorControllerProvider);
    expect(s.phase, OperatorPhase.failed);
    expect(s.log.last, contains('খুঁজে পেলাম না'));
  });
}
