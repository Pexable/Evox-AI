import 'package:evox_app/core/providers.dart';
import 'package:evox_app/features/admin/domain/admin_models.dart';
import 'package:evox_app/features/admin/domain/admin_repository.dart';
import 'package:evox_app/features/admin/presentation/admin_page.dart';
import 'package:evox_app/features/auth/domain/app_user.dart';
import 'package:evox_app/features/auth/domain/auth_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAdminRepository implements AdminRepository {
  final invited = <String>[];

  @override
  Future<List<AdminUser>> users() async => const [
        AdminUser(
          id: 1,
          email: 'owner@example.com',
          role: 'admin',
          status: 'active',
          dailyRequestLimit: 100,
          dailyTokenLimit: 100000,
          requestsToday: 4,
          tokensToday: 900,
        ),
        AdminUser(
          id: 2,
          email: 'alice@example.com',
          role: 'user',
          status: 'active',
          dailyRequestLimit: 50,
          dailyTokenLimit: 20000,
          requestsToday: 3,
          tokensToday: 120,
        ),
      ];

  @override
  Future<AdminUser> updateUser(
    int id, {
    String? status,
    int? dailyRequestLimit,
    int? dailyTokenLimit,
  }) =>
      throw UnimplementedError();

  @override
  Future<void> resetUsage(int id) async {}

  @override
  Future<List<AllowedEmail>> invites() async =>
      [const AllowedEmail(id: 1, email: 'bob@example.com', note: 'friend')];

  @override
  Future<void> invite(String email, {String? note}) async =>
      invited.add(email);

  @override
  Future<void> removeInvite(String email) async {}

  @override
  Future<List<AuditEntry>> audit() async => const [
        AuditEntry(
          id: 1,
          actorEmail: 'owner@example.com',
          action: 'allowlist.add',
          target: 'bob@example.com',
          createdAt: '2026-12-03T10:22:11.123456',
        ),
      ];

  final toolList = <ToolPackageInfo>[
    const ToolPackageInfo(
      name: 'wiki_bn',
      title: 'Wiki',
      version: '1.0.0',
      kind: 'open_url',
      audience: 'all',
      enabled: true,
      description: 'Searches Wikipedia.',
      source: 'admin_app',
      versions: ['1.0.0'],
    ),
  ];
  final installed = <Map<String, dynamic>>[];

  @override
  Future<List<ToolPackageInfo>> tools() async => List.of(toolList);

  @override
  Future<void> checkTool(Map<String, dynamic> manifest) async {}

  @override
  Future<ToolInstallResult> installTool(Map<String, dynamic> manifest) async {
    installed.add(manifest);
    return ToolInstallResult('created', toolList.first);
  }

  @override
  Future<ToolPackageInfo> setToolEnabled(String name, bool enabled) async =>
      toolList.first;

  @override
  Future<ToolPackageInfo> rollbackTool(String name, String version) async =>
      toolList.first;

  @override
  Future<void> deleteTool(String name) async {}

  @override
  Future<List<ProviderInfo>> providers() async => const [
        ProviderInfo(name: 'gemini', configured: true, model: 'gemini-test'),
      ];
}

class _SignedInRepository implements AuthRepository {
  @override
  Future<AppUser?> restoreSession() async => const AppUser(
        id: 1,
        email: 'owner@example.com',
        role: 'admin',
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

Widget _app(AdminRepository repo) => ProviderScope(
      overrides: [
        initialServerUrlProvider.overrideWithValue('http://localhost:8000'),
        authRepositoryProvider.overrideWithValue(_SignedInRepository()),
        adminRepositoryProvider.overrideWithValue(repo),
      ],
      child: const MaterialApp(home: AdminPage()),
    );

void main() {
  testWidgets('users tab shows the owner as unlimited and users with limits',
      (tester) async {
    await tester.pumpWidget(_app(_FakeAdminRepository()));
    await tester.pumpAndSettle();

    expect(find.text('owner@example.com'), findsOneWidget);
    expect(find.text('No limits · 4 requests today'), findsOneWidget);
    expect(find.text('alice@example.com'), findsOneWidget);
    expect(
      find.text('Requests 3/50 · Tokens 120/20000'),
      findsOneWidget,
    );
  });

  testWidgets('invites tab lists invitations and can add one', (tester) async {
    final repo = _FakeAdminRepository();
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Invites'));
    await tester.pumpAndSettle();
    expect(find.text('bob@example.com'), findsOneWidget);

    await tester.tap(find.text('Invite an email'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'carol@example.com');
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();

    expect(repo.invited, ['carol@example.com']);
  });

  testWidgets('system tab shows the AI brain status', (tester) async {
    await tester.pumpWidget(_app(_FakeAdminRepository()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('System'));
    await tester.pumpAndSettle();
    expect(find.text('gemini'), findsOneWidget);
    expect(find.text('gemini-test'), findsOneWidget);
    expect(find.text('Key set'), findsOneWidget);
  });

  testWidgets('tools tab lists installed tools and installs a pasted file',
      (tester) async {
    final repo = _FakeAdminRepository();
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Tools'));
    await tester.pumpAndSettle();
    expect(find.text('Wiki  •  v1.0.0'), findsOneWidget);

    await tester.tap(find.text('Install a tool'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'not json');
    await tester.tap(find.widgetWithText(FilledButton, 'Install'));
    await tester.pumpAndSettle();
    expect(find.textContaining('not a valid JSON'), findsOneWidget);
    expect(repo.installed, isEmpty);

    await tester.enterText(find.byType(TextField).first, '{"name":"x"}');
    await tester.tap(find.widgetWithText(FilledButton, 'Install'));
    await tester.pumpAndSettle();
    expect(repo.installed, [
      {'name': 'x'},
    ]);
  });
}
