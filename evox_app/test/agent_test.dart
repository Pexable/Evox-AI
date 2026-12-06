import 'package:evox_app/core/agent/agent_actions.dart';
import 'package:evox_app/core/agent/agent_runner.dart';
import 'package:evox_app/core/agent/contact_lookup.dart';
import 'package:evox_app/core/agent/contact_match.dart';
import 'package:evox_app/core/agent/device_services.dart';
import 'package:evox_app/core/agent/tools_repository.dart';
import 'package:evox_app/core/error/app_exception.dart';
import 'package:evox_app/core/providers.dart';
import 'package:evox_app/features/account/domain/account_models.dart';
import 'package:evox_app/features/auth/domain/app_user.dart';
import 'package:evox_app/features/auth/domain/auth_repository.dart';
import 'package:evox_app/features/chat/domain/chat_models.dart';
import 'package:evox_app/features/chat/domain/chat_repository.dart';
import 'package:evox_app/features/chat/presentation/chat_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _book = [
  ContactEntry('Rabin', ['01711-111111', '+8801711111111']),
  ContactEntry('রবিন ভাই', ['01822 222222']),
  ContactEntry('Rabin Ahmed', ['01933333333']),
  ContactEntry('Mom', ['01544444444']),
];

class _FakeOpener implements UrlOpener {
  final opened = <Uri>[];
  bool ok = true;

  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return ok;
  }
}

class _FakeContacts implements ContactsService {
  _FakeContacts({this.denied = false});

  final bool denied;

  @override
  Future<List<ContactEntry>> all() async {
    if (denied) throw const ContactsPermissionDenied();
    return _book;
  }
}

class _FakeTools implements ToolsRepository {
  _FakeTools({this.error});

  final AppException? error;
  final queries = <String>[];
  final reports = <ContactLookup>[];
  List<CustomTool> custom = const [];
  int customCalls = 0;

  @override
  Future<List<CustomTool>> customTools() async {
    customCalls++;
    return custom;
  }

  @override
  Future<void> reportContactResult({
    required int conversationId,
    required ContactLookup lookup,
  }) async {
    reports.add(lookup);
  }

  @override
  Future<VideoResult> youtubeVideo(String query) async {
    queries.add(query);
    if (error != null) throw error!;
    return const VideoResult('vid123', 'Song');
  }
}

class _FakeCaller implements PhoneCaller {
  final called = <String>[];

  @override
  Future<bool> call(String number) async {
    called.add(number);
    return true;
  }
}

class _FakeChat implements ChatRepository {
  _FakeChat(this.replyText);

  final String replyText;

  @override
  Future<List<ConversationSummary>> conversations() async => const [];

  @override
  Future<List<ChatMessage>> messages(int conversationId) async => const [];

  @override
  Future<void> deleteConversation(int conversationId) async {}

  @override
  Future<ChatReply> send(String message, {int? conversationId}) async =>
      ChatReply(
        conversationId: 1,
        reply: replyText,
        usage: const UsageInfo(
          requestsToday: 1,
          tokensToday: 15,
          dailyRequestLimit: 100,
          dailyTokenLimit: 100000,
        ),
      );
}

class _SignedIn implements AuthRepository {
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

AgentRunner _runner({
  _FakeOpener? opener,
  _FakeContacts? contacts,
  _FakeTools? tools,
}) =>
    AgentRunner(
      opener: opener ?? _FakeOpener(),
      contacts: contacts ?? _FakeContacts(),
      tools: tools ?? _FakeTools(),
    );

void main() {
  group('matchContacts', () {
    test('exact name wins over partial matches', () {
      final r = matchContacts(_book, 'Rabin');
      expect(r.map((o) => o.name).toSet(), {'Rabin'});
    });

    test('numbers are cleaned and duplicates removed', () {
      final r = matchContacts(_book, 'Rabin');
      expect(r.map((o) => o.number).toList(), ['01711111111', '+8801711111111']);
    });

    test('matches a Bangla contact from a two-spelling query', () {
      final r = matchContacts([_book[1], _book[3]], 'Rabin / রবিন');
      expect(r.single.name, 'রবিন ভাই');
    });

    test('partial match gives every candidate', () {
      final r = matchContacts([_book[2], _book[3]], 'rabin');
      expect(r.single.name, 'Rabin Ahmed');
    });

    group('spelling and language differences', () {
      const maria = [
        ContactEntry('মারিয়া আপু', ['01700000001']),
        ContactEntry('নাইম ভাই মারিয়া', ['01700000002']),
        ContactEntry('Maria Rahman', ['01700000003']),
        ContactEntry('Naim', ['01700000004']),
      ];

      String? top(String q) {
        final r = matchContacts(maria, q);
        return r.isEmpty ? null : r.first.name;
      }

      test('"মারিয়া" prefers the contact whose name is just that', () {
        expect(top('মারিয়া'), 'মারিয়া আপু');
        expect(matchContacts(maria, 'মারিয়া').length, 1);
      });

      test('English spelling finds the Bangla contact', () {
        for (final q in ['Maria', 'Mariya', 'Mariyaa', 'মরিয়া']) {
          expect(matchContacts(maria, q).map((o) => o.name),
              contains('মারিয়া আপু'),
              reason: q);
        }
      });

      test('a full name picks the right person', () {
        expect(top('Naim Maria'), 'নাইম ভাই মারিয়া');
        expect(top('নাইম'), 'Naim');
      });

      test('different people are not mixed up', () {
        expect(matchContacts(maria, 'Zoya'), isEmpty);
      });

      test('sameName ignores ভাই/আপু', () {
        expect(sameName('মারিয়া', 'মারিয়া আপু'), isTrue);
        expect(sameName('Maria', 'মারিয়া'), isFalse);
      });
    });

    group('partial match and number search', () {
      test('the exact word inside a longer name beats a lookalike', () {
        const book = [
          ContactEntry('Rabbi Vai', ['01752179999']),
          ContactEntry('Snk Rabin 18/2', ['01700000011']),
          ContactEntry('Snk Rabin 6EB', ['01700000012']),
          ContactEntry('Snk Rabbi 17/2', ['01700000013']),
        ];
        for (final q in ['Rabin', 'রবিন / Rabin']) {
          final names = matchContacts(book, q).map((o) => o.name).toSet();
          expect(names, {'Snk Rabin 18/2', 'Snk Rabin 6EB'}, reason: q);
        }
        expect(matchContacts(book, 'Rabbi').first.name, 'Rabbi Vai');
      });

      test('looksLikeNumber', () {
        expect(looksLikeNumber('+880 1711-111111'), isTrue);
        expect(looksLikeNumber('Rabin'), isFalse);
        expect(looksLikeNumber('2sig'), isFalse);
      });

      test('+880 and 01 forms are the same number', () {
        final r = findContactsByNumber(_book, '+880 1711-111111');
        expect(r.map((o) => o.name).toSet(), {'Rabin'});
        expect(findContactsByNumber(_book, '01999999999'), isEmpty);
        expect(findContactsByNumber(_book, '12'), isEmpty);
      });
    });

    test('unknown name gives nothing', () {
      expect(matchContacts(_book, 'Zoya'), isEmpty);
      expect(matchContacts(_book, '  '), isEmpty);
    });
  });

  group('extra tools installed by the owner', () {
    const wiki = CustomTool(
      name: 'wikipedia_bn',
      template: 'https://bn.wikipedia.org/w/index.php?search={input}',
      maxLength: 20,
    );

    test('the link is built from the template and the text is encoded', () {
      final uri = wiki.uriFor('বাংলাদেশ  ');
      expect(uri!.host, 'bn.wikipedia.org');
      expect(uri.queryParameters['search'], 'বাংলাদেশ');
    });

    test('empty input, long input and a non-https template are handled', () {
      expect(wiki.uriFor('   '), isNull);
      expect(wiki.uriFor('a' * 50)!.queryParameters['search'], 'a' * 20);
      const plain = CustomTool(name: 'x', template: 'http://a.com/?q={input}');
      expect(plain.uriFor('hi'), isNull);
    });

    test('the AI text cannot change the host', () {
      const open = CustomTool(name: 'x', template: 'https://a.com/?q={input}');
      final uri = open.uriFor('@evil.com/ and ../../x');
      expect(uri!.host, 'a.com');
    });

    test('an unknown tag is run through the installed tool list', () async {
      final opener = _FakeOpener();
      final tools = _FakeTools()..custom = const [wiki];
      final runner = _runner(opener: opener, tools: tools);
      final out =
          await runner.perform(const AgentAction('wikipedia_bn', 'ঢাকা'));
      expect(out.note, isNull);
      expect(opener.opened.single.host, 'bn.wikipedia.org');
      await runner.perform(const AgentAction('wikipedia_bn', 'চট্টগ্রাম'));
      expect(tools.customCalls, 1); // the list is kept after the first look
    });

    test('a tool that is not installed does nothing', () async {
      final opener = _FakeOpener();
      final out = await _runner(opener: opener)
          .perform(const AgentAction('wikipedia_bn', 'ঢাকা'));
      expect(opener.opened, isEmpty);
      expect(out.note, isNotNull);
    });
  });

  group('AgentRunner', () {
    test('play_song opens the YouTube app, then the web link', () async {
      final opener = _FakeOpener()..ok = false;
      final out = await _runner(opener: opener, tools: _FakeTools())
          .perform(const AgentAction('play_song', 'song'));
      expect(opener.opened.map((u) => u.toString()).toList(),
          ['vnd.youtube:vid123', 'https://www.youtube.com/watch?v=vid123']);
      expect(out.note, isNotNull);
    });

    test('play_song opens the exact video', () async {
      final opener = _FakeOpener();
      final tools = _FakeTools();
      final out = await _runner(opener: opener, tools: tools)
          .perform(const AgentAction('play_song', 'আমার সোনার বাংলা'));
      expect(tools.queries, ['আমার সোনার বাংলা']);
      expect(opener.opened.single.toString(), 'vnd.youtube:vid123');
      expect(out.note, isNull);
    });

    test('play_song falls back to the search page without a key', () async {
      final opener = _FakeOpener();
      final out = await _runner(
        opener: opener,
        tools: _FakeTools(
          error: const AppException('youtube_not_configured', 'no key'),
        ),
      ).perform(const AgentAction('play_song', 'song'));
      expect(opener.opened.single.path, '/results');
      expect(out.note, contains('YouTube key'));
    });

    test('call_contact never dials: it asks first', () async {
      final out = await _runner()
          .perform(const AgentAction('call_contact', 'Rabin / রবিন'));
      expect(out.pending, isNotNull);
      expect(out.pending!.options.first.number, '01711111111');
    });

    test('call_contact with an unknown name explains', () async {
      final out = await _runner()
          .perform(const AgentAction('call_contact', 'Zoya'));
      expect(out.pending, isNull);
      expect(out.note, contains('Zoya'));
    });

    test('every call_contact outcome has an honest message', () async {
      final none = await _runner()
          .perform(const AgentAction('call_contact', 'Zoya / জোয়া'));
      expect(none.lookup!.status, ContactStatus.notFound);
      expect(none.message, contains('পাওয়া যায়নি'));
      expect(none.message, contains('কোনো কল শুরু করা হয়নি'));
      expect(none.message, isNot(contains('প্রস্তুতি')));

      final byDigits = await _runner()
          .perform(const AgentAction('call_contact', '01999999999'));
      expect(byDigits.message, contains('নম্বরে'));

      final byNum = await _runner()
          .perform(const AgentAction('call_contact', '+8801711111111'));
      expect(byNum.pending, isNotNull);
      expect(byNum.lookup!.names, ['Rabin']);
      expect(byNum.lookup!.byNumber, isTrue);

      final denied = await _runner(contacts: _FakeContacts(denied: true))
          .perform(const AgentAction('call_contact', 'Rabin'));
      expect(denied.lookup!.status, ContactStatus.permissionDenied);
      expect(denied.message, contains('অনুমতি'));
    });

    test('call_contact without permission explains', () async {
      final out = await _runner(contacts: _FakeContacts(denied: true))
          .perform(const AgentAction('call_contact', 'Rabin'));
      expect(out.pending, isNull);
      expect(out.note, contains('অনুমতি'));
    });

    test('call with a number also needs confirmation', () async {
      final out = await _runner()
          .perform(const AgentAction('call', '+880 1711-111111'));
      expect(out.pending!.options.single.number, '+8801711111111');
    });

    test('unknown tools do nothing dangerous', () async {
      final opener = _FakeOpener();
      final out = await _runner(opener: opener)
          .perform(const AgentAction('delete_everything', 'x'));
      expect(opener.opened, isEmpty);
      expect(out.note, isNotNull);
    });
  });

  group('call confirmation in the chat', () {
    Widget app(
      _FakeCaller caller, {
      String reply = 'কল প্রস্তুত করছি। [[action:call_contact|Rabin / রবিন]]',
      _FakeTools? tools,
    }) =>
        ProviderScope(
          overrides: [
            initialServerUrlProvider.overrideWithValue('http://localhost:8000'),
            authRepositoryProvider.overrideWithValue(_SignedIn()),
            chatRepositoryProvider.overrideWithValue(
              _FakeChat(reply),
            ),
            urlOpenerProvider.overrideWithValue(_FakeOpener()),
            contactsServiceProvider.overrideWithValue(_FakeContacts()),
            toolsRepositoryProvider.overrideWithValue(tools ?? _FakeTools()),
            phoneCallerProvider.overrideWithValue(caller),
          ],
          child: const MaterialApp(home: ChatPage()),
        );

    testWidgets('nothing is dialed until the user presses a number',
        (tester) async {
      final caller = _FakeCaller();
      await tester.pumpWidget(app(caller));
      await tester.enterText(find.byType(TextField), 'Rabin ke call dao');
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();

      expect(find.text('Rabin  •  01711111111'), findsOneWidget);
      expect(find.textContaining('[[action'), findsNothing);
      expect(caller.called, isEmpty);

      await tester.tap(find.text('Rabin  •  01711111111'));
      await tester.pumpAndSettle();
      expect(caller.called, ['01711111111']);
      expect(find.text('Rabin  •  01711111111'), findsNothing);
    });

    testWidgets('cancel does not dial', (tester) async {
      final caller = _FakeCaller();
      await tester.pumpWidget(app(caller));
      await tester.enterText(find.byType(TextField), 'call Rabin');
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('না, বাতিল'));
      await tester.pumpAndSettle();
      expect(caller.called, isEmpty);
      expect(find.text('কল বাতিল করেছি।'), findsOneWidget);
    });

    testWidgets('unknown name: no "calling" text, an honest message instead',
        (tester) async {
      final caller = _FakeCaller();
      final tools = _FakeTools();
      await tester.pumpWidget(
        app(
          caller,
          reply: 'Zoya কে কল করার প্রস্তুতি নিচ্ছি। [[action:call_contact|Zoya]]',
          tools: tools,
        ),
      );
      await tester.enterText(find.byType(TextField), 'Zoya ke call dao');
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();

      expect(find.textContaining('প্রস্তুতি'), findsNothing);
      expect(find.textContaining('কন্টাক্ট লিস্টে কাউকে পাওয়া যায়নি'),
          findsOneWidget);
      expect(find.text('না, বাতিল'), findsNothing);
      expect(caller.called, isEmpty);
      expect(tools.reports.single.status, ContactStatus.notFound);
    });

    testWidgets('found: the message comes from the search, not from the AI',
        (tester) async {
      await tester.pumpWidget(app(_FakeCaller()));
      await tester.enterText(find.byType(TextField), 'call Rabin');
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();

      expect(find.textContaining('কল প্রস্তুত করছি'), findsNothing);
      expect(find.textContaining('পেয়েছি'), findsOneWidget);
    });
  });

  test('operate becomes a waiting task and opens nothing by itself', () async {
    final opener = _FakeOpener();
    final outcome = await _runner(opener: opener)
        .perform(const AgentAction('operate', ' Chrome খুলে wikipedia.org এ যাও '));
    expect(outcome.operateGoal, 'Chrome খুলে wikipedia.org এ যাও');
    expect(opener.opened, isEmpty);

    final empty = await _runner().perform(const AgentAction('operate', '  '));
    expect(empty.operateGoal, isNull);
  });
}
