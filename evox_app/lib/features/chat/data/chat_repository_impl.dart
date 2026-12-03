import '../../../core/network/api_client.dart';
import '../domain/chat_models.dart';
import '../domain/chat_repository.dart';

class ChatRepositoryImpl implements ChatRepository {
  ChatRepositoryImpl(this._api);

  final ApiClient _api;

  @override
  Future<ChatReply> send(String message, {int? conversationId}) async {
    final json = await _api.post(
      '/chat',
      data: {
        'message': message,
        if (conversationId != null) 'conversation_id': conversationId,
      },
    );
    return ChatReply.fromJson(json);
  }

  @override
  Future<List<ConversationSummary>> conversations() async {
    final rows = await _api.getList('/conversations');
    return rows
        .map((e) => ConversationSummary.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<List<ChatMessage>> messages(int conversationId) async {
    final rows = await _api.getList('/conversations/$conversationId/messages');
    return rows
        .map((e) => ChatMessage.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> deleteConversation(int conversationId) =>
      _api.delete('/conversations/$conversationId');
}
