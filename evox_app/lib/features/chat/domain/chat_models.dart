import '../../account/domain/account_models.dart';

class ChatMessage {
  const ChatMessage({
    required this.role,
    required this.content,
    this.id,
    this.rating,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
        role: json['role'] as String,
        content: json['content'] as String,
        id: json['id'] as int?,
      );

  final String role; // 'user' or 'assistant'
  final String content;

  /// The server's id (only known for saved messages). Needed to rate an answer.
  final int? id;

  /// 1 = 👍, -1 = 👎, null = not rated.
  final int? rating;

  ChatMessage withRating(int? value) =>
      ChatMessage(role: role, content: content, id: id, rating: value);

  bool get isUser => role == 'user';
}

class ConversationSummary {
  const ConversationSummary({
    required this.id,
    required this.title,
    required this.updatedAt,
  });

  factory ConversationSummary.fromJson(Map<String, dynamic> json) =>
      ConversationSummary(
        id: json['id'] as int,
        title: json['title'] as String,
        updatedAt: json['updated_at'] as String,
      );

  final int id;
  final String title;
  final String updatedAt;

  /// "2026-12-03T10:22:11.123" -> "2026-12-03 10:22" (UTC).
  String get shortTime {
    final text = updatedAt.replaceFirst('T', ' ');
    return text.length >= 16 ? text.substring(0, 16) : text;
  }
}

class ChatReply {
  const ChatReply({
    required this.conversationId,
    required this.reply,
    required this.usage,
    this.messageId,
  });

  factory ChatReply.fromJson(Map<String, dynamic> json) => ChatReply(
        conversationId: json['conversation_id'] as int,
        reply: (json['reply'] as Map<String, dynamic>)['content'] as String,
        usage: UsageInfo.fromJson(json['usage'] as Map<String, dynamic>),
        messageId: (json['reply'] as Map<String, dynamic>)['id'] as int?,
      );

  final int conversationId;
  final String reply;
  final UsageInfo usage;

  /// The server id of the answer (to rate it with 👍/👎).
  final int? messageId;
}
