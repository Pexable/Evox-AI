import 'package:evox_app/core/error/app_exception.dart';
import 'package:evox_app/core/providers.dart';
import 'package:evox_app/features/account/domain/account_models.dart';
import 'package:evox_app/features/auth/domain/app_user.dart';
import 'package:evox_app/features/auth/domain/auth_repository.dart';
import 'package:evox_app/features/chat/domain/chat_models.dart';
import 'package:evox_app/features/chat/domain/chat_repository.dart';
import 'package:evox_app/features/chat/presentation/chat_page.dart';
import 'package:evox_app/features/feedback/domain/feedback_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Chat implements ChatRepository {
  @override
  Future<List<ConversationSummary>> conversations() async => const [];

  @override
  Future<List<ChatMessage>> messages(int conversationId) async => const [];

  @override
  Future<void> deleteConversation(int conversationId) async {}

  @override
  Future<ChatReply> send(String message, {int? conversationId}) async =>
      const ChatReply(
        conversationId: 7,
        reply: 'It is big.',
        messageId: 42,
        usage: UsageInfo(
          requestsToday: 1,
          tokensToday: 5,
          dailyRequestLimit: 100,
          dailyTokenLimit: 1000,
        ),
      );
}

class _Feedback implements FeedbackRepository {
  _Feedback({this.fail = false});

  final bool fail;
  final calls = <String>[];

  @override
  Future<FeedbackResult> rate(int messageId, int rating,
      {String? correction}) async {
    if (fail) throw const AppException('rate_limited', 'Too many requests.');
    calls.add('$messageId:$rating:${correction ?? ''}');
    return FeedbackResult(
      rating: rating,
      lessonSaved: correction != null && correction.isNotEmpty,
    );
  }

  @override
  Future<Map<int, int>> ratings(int conversationId) async => {};
}

class _SignedIn implements AuthRepository {
  @override
  Future<AppUser?> restoreSession() async => const AppUser(
        id: 1,
        email: 'a@example.com',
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

Widget _app(FeedbackRepository feedback) => ProviderScope(
      overrides: [
        initialServerUrlProvider.overrideWithValue('http://localhost:8000'),
        authRepositoryProvider.overrideWithValue(_SignedIn()),
        chatRepositoryProvider.overrideWithValue(_Chat()),
        feedbackRepositoryProvider.overrideWithValue(feedback),
      ],
      child: const MaterialApp(home: ChatPage()),
    );

Future<void> _ask(WidgetTester tester) async {
  await tester.enterText(find.byType(TextField), 'how big?');
  await tester.tap(find.byTooltip('Send'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('thumbs up is sent and shown as selected', (tester) async {
    final fb = _Feedback();
    await tester.pumpWidget(_app(fb));
    await _ask(tester);

    await tester.tap(find.byKey(const Key('thumb-up-42')));
    await tester.pumpAndSettle();

    expect(fb.calls, ['42:1:']);
    expect(find.byIcon(Icons.thumb_up), findsOneWidget);
  });

  testWidgets('thumbs down asks for a correction and sends it', (tester) async {
    final fb = _Feedback();
    await tester.pumpWidget(_app(fb));
    await _ask(tester);

    await tester.tap(find.byKey(const Key('thumb-down-42')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('correction-field')), 'Answer short');
    await tester.tap(find.byKey(const Key('correction-send')));
    await tester.pumpAndSettle();

    expect(fb.calls, ['42:-1:Answer short']);
    expect(find.textContaining('শিখে রাখলাম'), findsOneWidget);
  });

  testWidgets('cancelling the dialog sends nothing', (tester) async {
    final fb = _Feedback();
    await tester.pumpWidget(_app(fb));
    await _ask(tester);

    await tester.tap(find.byKey(const Key('thumb-down-42')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('বাদ দিন'));
    await tester.pumpAndSettle();

    expect(fb.calls, isEmpty);
  });

  testWidgets('an error is shown instead of a false success', (tester) async {
    await tester.pumpWidget(_app(_Feedback(fail: true)));
    await _ask(tester);

    await tester.tap(find.byKey(const Key('thumb-up-42')));
    await tester.pumpAndSettle();

    expect(find.text('Too many requests.'), findsOneWidget);
  });
}
