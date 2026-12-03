import 'chat_models.dart';

abstract class ChatRepository {
  /// Sends one message. Pass [conversationId] to continue an existing chat.
  Future<ChatReply> send(String message, {int? conversationId});
}
