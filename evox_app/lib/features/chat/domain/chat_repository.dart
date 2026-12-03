import 'chat_models.dart';

abstract class ChatRepository {
  /// Sends one message. Pass [conversationId] to continue an existing chat.
  Future<ChatReply> send(String message, {int? conversationId});

  /// Newest first.
  Future<List<ConversationSummary>> conversations();

  Future<List<ChatMessage>> messages(int conversationId);

  Future<void> deleteConversation(int conversationId);
}
