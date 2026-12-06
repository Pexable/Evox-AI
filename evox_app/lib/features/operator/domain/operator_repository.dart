import '../../../core/operator/screen_operator.dart';

/// The server's answer: one action to do next.
class OperatorPlan {
  const OperatorPlan({
    required this.say,
    required this.type,
    required this.action,
    required this.needsConfirm,
  });

  factory OperatorPlan.fromJson(Map<String, dynamic> json) {
    final action = Map<String, dynamic>.from(json['action'] as Map);
    return OperatorPlan(
      say: (json['say'] as String?) ?? '',
      type: (action['type'] as String?) ?? 'fail',
      action: action,
      needsConfirm: json['needs_confirm'] == true,
    );
  }

  final String say;
  final String type;
  final Map<String, dynamic> action;
  final bool needsConfirm;

  int get id => (action['id'] as num?)?.toInt() ?? -1;
  String get text => (action['text'] as String?) ?? '';
  String get label => (action['label'] as String?) ?? '';
  String get url => (action['url'] as String?) ?? '';
  String get question => (action['question'] as String?) ?? '';
  String get message => (action['message'] as String?) ?? '';
  bool get down => action['dir'] != 'up';
}

abstract class OperatorRepository {
  Future<OperatorPlan> step({
    required String goal,
    required int step,
    required ScreenSnapshot screen,
    required List<String> history,
  });
}
