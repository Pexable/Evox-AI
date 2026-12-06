import 'package:flutter/services.dart';

/// One visible thing on the phone screen (a button, a text, an input box...).
class ScreenNode {
  const ScreenNode({
    required this.id,
    this.text = '',
    this.desc = '',
    this.kind = 'other',
    this.click = false,
    this.edit = false,
    this.scroll = false,
    this.password = false,
  });

  factory ScreenNode.fromMap(Map<Object?, Object?> m) => ScreenNode(
        id: (m['id'] as num?)?.toInt() ?? -1,
        text: (m['text'] as String?) ?? '',
        desc: (m['desc'] as String?) ?? '',
        kind: (m['kind'] as String?) ?? 'other',
        click: m['click'] == true,
        edit: m['edit'] == true,
        scroll: m['scroll'] == true,
        password: m['password'] == true,
      );

  final int id;
  final String text;
  final String desc;
  final String kind;
  final bool click;
  final bool edit;
  final bool scroll;
  final bool password;

  Map<String, dynamic> toJson() => {
        'id': id,
        'text': text,
        'desc': desc,
        'kind': kind,
        'click': click,
        'edit': edit,
        'scroll': scroll,
        'password': password,
      };
}

class ScreenSnapshot {
  const ScreenSnapshot({required this.package, required this.nodes});

  final String package;
  final List<ScreenNode> nodes;
}

/// Reads the screen and taps/types on it (Android Accessibility service). Behind an
/// interface so tests use a fake.
abstract class ScreenOperator {
  Future<bool> isEnabled();
  Future<void> openSettings();

  /// While true, the volume-down key stops the task (and works normally otherwise).
  Future<void> setOperating(bool on);

  /// True once if the user pressed the emergency stop key (volume down).
  Future<bool> stopRequested();

  Future<ScreenSnapshot> snapshot();
  Future<bool> click(int id);
  Future<bool> setText(int id, String text);
  Future<bool> scroll(int id, {required bool down});
  Future<bool> back();
  Future<bool> home();
  Future<bool> bringToFront();

  /// Sends EVOX to the back so the app the user was in (Chrome) is in front again.
  Future<bool> moveToBack();
}

class MethodChannelScreenOperator implements ScreenOperator {
  static const _channel = MethodChannel('evox/operator');

  Future<bool> _bool(String method, [Map<String, Object?>? args]) async {
    final r = await _channel.invokeMethod<bool>(method, args);
    return r ?? false;
  }

  @override
  Future<bool> isEnabled() async {
    try {
      return await _bool('isEnabled');
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<void> openSettings() async {
    await _channel.invokeMethod<bool>('openSettings');
  }

  @override
  Future<void> setOperating(bool on) async {
    await _bool('setOperating', {'on': on});
  }

  @override
  Future<bool> stopRequested() => _bool('stopRequested');

  @override
  Future<ScreenSnapshot> snapshot() async {
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>('snapshot');
    final list = (raw?['nodes'] as List<Object?>?) ?? const [];
    return ScreenSnapshot(
      package: (raw?['package'] as String?) ?? '',
      nodes: [
        for (final n in list)
          if (n is Map<Object?, Object?>) ScreenNode.fromMap(n),
      ],
    );
  }

  @override
  Future<bool> click(int id) => _bool('click', {'id': id});

  @override
  Future<bool> setText(int id, String text) => _bool('setText', {'id': id, 'text': text});

  @override
  Future<bool> scroll(int id, {required bool down}) =>
      _bool('scroll', {'id': id, 'down': down});

  @override
  Future<bool> back() => _bool('back');

  @override
  Future<bool> home() => _bool('home');

  @override
  Future<bool> bringToFront() => _bool('bringToFront');

  @override
  Future<bool> moveToBack() => _bool('moveToBack');
}
