import 'dart:typed_data';

import 'package:evox_app/core/error/app_exception.dart';
import 'package:evox_app/core/providers.dart';
import 'package:evox_app/core/voice/audio_capture.dart';
import 'package:evox_app/core/voice/speaker.dart';
import 'package:evox_app/core/voice/speech_text.dart';
import 'package:evox_app/features/account/domain/account_models.dart';
import 'package:evox_app/features/auth/domain/app_user.dart';
import 'package:evox_app/features/auth/domain/auth_repository.dart';
import 'package:evox_app/features/chat/domain/chat_models.dart';
import 'package:evox_app/features/chat/domain/chat_repository.dart';
import 'package:evox_app/features/chat/presentation/chat_page.dart';
import 'package:evox_app/features/voice/domain/voice_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeCapture implements AudioCapture {
  _FakeCapture({this.granted = true, int bytes = 40000})
      : wav = Uint8List(bytes);

  final bool granted;
  final Uint8List wav;
  bool cancelled = false;

  @override
  Future<bool> ensurePermission() async => granted;

  @override
  Future<double?> level() async => null;

  @override
  Future<bool> start() async => granted;

  @override
  Future<Uint8List?> stop() async => wav;

  @override
  Future<void> cancel() async => cancelled = true;

  @override
  Future<void> dispose() async {}
}

class _FakeVoiceRepository implements VoiceRepository {
  _FakeVoiceRepository({this.error});

  final AppException? error;
  int calls = 0;

  @override
  Future<String> transcribe(Uint8List wav) async {
    calls++;
    if (error != null) throw error!;
    return 'আমাকে একটা গান শোনাও';
  }
}

class _FakeSpeaker implements Speaker {
  final spoken = <String>[];

  @override
  set onDone(void Function()? callback) {}

  @override
  Future<String?> speak(String text) async {
    spoken.add(text);
    return null;
  }

  @override
  Future<void> stop() async {}
}

class _FakeChatRepository implements ChatRepository {
  final sent = <String>[];

  @override
  Future<List<ConversationSummary>> conversations() async => const [];

  @override
  Future<List<ChatMessage>> messages(int conversationId) async => const [];

  @override
  Future<void> deleteConversation(int conversationId) async {}

  @override
  Future<ChatReply> send(String message, {int? conversationId}) async {
    sent.add(message);
    return ChatReply(
      conversationId: 1,
      reply: 'Answer: $message',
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

Widget _app({
  required _FakeChatRepository chat,
  required _FakeCapture capture,
  required _FakeVoiceRepository voice,
  required _FakeSpeaker speaker,
}) =>
    ProviderScope(
      overrides: [
        initialServerUrlProvider.overrideWithValue('http://localhost:8000'),
        authRepositoryProvider.overrideWithValue(_SignedInRepository()),
        chatRepositoryProvider.overrideWithValue(chat),
        audioCaptureProvider.overrideWithValue(capture),
        voiceRepositoryProvider.overrideWithValue(voice),
        speakerProvider.overrideWithValue(speaker),
      ],
      child: const MaterialApp(home: ChatPage()),
    );

void main() {
  testWidgets('speaking sends the transcript as a chat message', (tester) async {
    final chat = _FakeChatRepository();
    final voice = _FakeVoiceRepository();
    await tester.pumpWidget(
      _app(
        chat: chat,
        capture: _FakeCapture(),
        voice: voice,
        speaker: _FakeSpeaker(),
      ),
    );

    await tester.tap(find.byTooltip('Voice'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(find.textContaining('শুনছি'), findsOneWidget);

    await tester.tap(find.text('Stop and send'));
    await tester.pumpAndSettle();

    expect(voice.calls, 1);
    expect(chat.sent, ['আমাকে একটা গান শোনাও']);
    expect(find.text('Answer: আমাকে একটা গান শোনাও'), findsOneWidget);
  });

  testWidgets('answers are read aloud only when the speaker switch is on',
      (tester) async {
    final speaker = _FakeSpeaker();
    await tester.pumpWidget(
      _app(
        chat: _FakeChatRepository(),
        capture: _FakeCapture(),
        voice: _FakeVoiceRepository(),
        speaker: speaker,
      ),
    );

    await tester.enterText(find.byType(TextField), 'one');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(speaker.spoken, isEmpty);

    await tester.tap(find.byTooltip('Read answers aloud: off'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'two');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(speaker.spoken, ['Answer: two']);
  });

  testWidgets('refused microphone permission shows a clear message',
      (tester) async {
    final chat = _FakeChatRepository();
    await tester.pumpWidget(
      _app(
        chat: chat,
        capture: _FakeCapture(granted: false),
        voice: _FakeVoiceRepository(),
        speaker: _FakeSpeaker(),
      ),
    );

    await tester.tap(find.byTooltip('Voice'));
    await tester.pumpAndSettle();

    expect(find.textContaining('মাইক্রোফোনের অনুমতি'), findsOneWidget);
    expect(chat.sent, isEmpty);
    expect(find.byTooltip('Voice'), findsOneWidget); // back to normal
  });

  testWidgets('server could not hear speech: message shown, nothing sent',
      (tester) async {
    final chat = _FakeChatRepository();
    await tester.pumpWidget(
      _app(
        chat: chat,
        capture: _FakeCapture(),
        voice: _FakeVoiceRepository(
          error: const AppException('no_speech', 'I could not hear any speech.'),
        ),
        speaker: _FakeSpeaker(),
      ),
    );

    await tester.tap(find.byTooltip('Voice'));
    await tester.pump();
    await tester.tap(find.text('Stop and send'));
    await tester.pumpAndSettle();

    expect(find.text('I could not hear any speech.'), findsOneWidget);
    expect(chat.sent, isEmpty);
  });

  testWidgets('a too-short recording is not uploaded', (tester) async {
    final voice = _FakeVoiceRepository();
    await tester.pumpWidget(
      _app(
        chat: _FakeChatRepository(),
        capture: _FakeCapture(bytes: 100),
        voice: voice,
        speaker: _FakeSpeaker(),
      ),
    );

    await tester.tap(find.byTooltip('Voice'));
    await tester.pump();
    await tester.tap(find.text('Stop and send'));
    await tester.pumpAndSettle();

    expect(voice.calls, 0);
    expect(find.textContaining('খুব ছোট'), findsOneWidget);
  });

  testWidgets('cancel throws the recording away', (tester) async {
    final capture = _FakeCapture();
    final voice = _FakeVoiceRepository();
    await tester.pumpWidget(
      _app(
        chat: _FakeChatRepository(),
        capture: capture,
        voice: voice,
        speaker: _FakeSpeaker(),
      ),
    );

    await tester.tap(find.byTooltip('Voice'));
    await tester.pump();
    await tester.tap(find.byTooltip('Cancel recording'));
    await tester.pumpAndSettle();

    expect(capture.cancelled, isTrue);
    expect(voice.calls, 0);
  });

  group('speechText', () {
    test('removes markdown, links and action tags', () {
      const raw =
          '## Title\n**Bold** and `code` see [site](https://x.com) https://y.com\n- item one\n[[action:maps|Dhaka]]';
      final out = speechText(raw);
      expect(out.contains('*'), isFalse);
      expect(out.contains('`'), isFalse);
      expect(out.contains('http'), isFalse);
      expect(out.contains('action'), isFalse);
      expect(out.contains('Bold and code see site'), isTrue);
      expect(out.contains('item one'), isTrue);
    });

    test('cuts long text at a sentence end', () {
      final long = '${'বাক্য এক। ' * 600}শেষ';
      final out = speechText(long, maxChars: 100);
      expect(out.length <= 100, isTrue);
      expect(out.endsWith('।'), isTrue);
    });

    test('detects Bangla', () {
      expect(hasBangla('hello আমি'), isTrue);
      expect(hasBangla('hello'), isFalse);
    });
  });
}
