import '../../account/domain/account_models.dart';

class ChatMessage {
  const ChatMessage({required this.role, required this.content});

  final String role; // 'user' or 'assistant'
  final String content;

  bool get isUser => role == 'user';
}

class ChatReply {
  const ChatReply({
    required this.conversationId,
    required this.reply,
    required this.usage,
  });

  factory ChatReply.fromJson(Map<String, dynamic> json) => ChatReply(
        conversationId: json['conversation_id'] as int,
        reply: (json['reply'] as Map<String, dynamic>)['content'] as String,
        usage: UsageInfo.fromJson(json['usage'] as Map<String, dynamic>),
      );

  final int conversationId;
  final String reply;
  final UsageInfo usage;
}
