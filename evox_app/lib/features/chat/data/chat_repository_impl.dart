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
}
