import 'package:evox_app/core/providers.dart';
import 'package:evox_app/core/error/app_exception.dart';
import 'package:evox_app/features/account/domain/account_models.dart';
import 'package:evox_app/features/auth/domain/app_user.dart';
import 'package:evox_app/features/auth/domain/auth_repository.dart';
import 'package:evox_app/features/chat/domain/chat_models.dart';
import 'package:evox_app/features/chat/domain/chat_repository.dart';
import 'package:evox_app/features/chat/presentation/chat_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeChatRepository implements ChatRepository {
  _FakeChatRepository({this.fail = false});

  final bool fail;
  final sent = <String>[];
  final deleted = <int>[];

  @override
  Future<List<ConversationSummary>> conversations() async => const [
        ConversationSummary(
          id: 5,
          title: 'Old trip plan',
          updatedAt: '2026-12-02T08:15:00',
        ),
      ];

  @override
  Future<List<ChatMessage>> messages(int conversationId) async => const [
        ChatMessage(role: 'user', content: 'plan my trip'),
        ChatMessage(role: 'assistant', content: 'Here is a plan.'),
      ];

  @override
  Future<void> deleteConversation(int conversationId) async =>
      deleted.add(conversationId);

  @override
  Future<ChatReply> send(String message, {int? conversationId}) async {
    sent.add(message);
    if (fail) {
      throw const AppException('llm_error', 'The AI service returned an error.');
    }
    return ChatReply(
      conversationId: 7,
      reply: 'echo: $message',
      usage: const UsageInfo(
        requestsToday: 1,
        tokensToday: 15,
        dailyRequestLimit: 100,
        dailyTokenLimit: 100000,
      ),
    );
  }
}

class _SignedInRepository implements AuthRepository {
  @override
  Future<AppUser?> restoreSession() async => const AppUser(
        id: 1,
        email: 'alice@example.com',
        role: 'user',
        status: 'active',
      );

  @override
  Future<AppUser> login(String email, String password) =>
      throw UnimplementedError();

  @override
  Future<AppUser> register(String email, String password) =>
      throw UnimplementedError();

  @override
  Future<void> logout() async {}
}

Widget _app(ChatRepository repo) => ProviderScope(
      overrides: [
        initialServerUrlProvider.overrideWithValue('http://localhost:8000'),
        authRepositoryProvider.overrideWithValue(_SignedInRepository()),
        chatRepositoryProvider.overrideWithValue(repo),
      ],
      child: const MaterialApp(home: ChatPage()),
    );

void main() {
  testWidgets('shows the answer after sending a message', (tester) async {
    final repo = _FakeChatRepository();
    await tester.pumpWidget(_app(repo));

    await tester.enterText(find.byType(TextField), 'hello');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();

    expect(repo.sent, ['hello']);
    expect(find.text('hello'), findsOneWidget);
    expect(find.text('echo: hello'), findsOneWidget);
  });

  testWidgets('keeps the text and shows the error when the AI fails',
      (tester) async {
    await tester.pumpWidget(_app(_FakeChatRepository(fail: true)));

    await tester.enterText(find.byType(TextField), 'hello');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();

    expect(find.text('The AI service returned an error.'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'hello'), findsOneWidget);
  });

  testWidgets('history lists saved chats and opens one', (tester) async {
    await tester.pumpWidget(_app(_FakeChatRepository()));

    await tester.tap(find.byTooltip('History'));
    await tester.pumpAndSettle();
    expect(find.text('Old trip plan'), findsOneWidget);

    await tester.tap(find.text('Old trip plan'));
    await tester.pumpAndSettle();

    expect(find.text('plan my trip'), findsOneWidget);
    expect(find.text('Here is a plan.'), findsOneWidget);
  });

  testWidgets('history can delete a chat after confirmation', (tester) async {
    final repo = _FakeChatRepository();
    await tester.pumpWidget(_app(repo));

    await tester.tap(find.byTooltip('History'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(repo.deleted, [5]);
  });
}
