import 'package:evox_app/core/error/app_exception.dart';
import 'package:evox_app/core/providers.dart';
import 'package:evox_app/features/admin/domain/admin_models.dart';
import 'package:evox_app/features/mytools/domain/my_tools_repository.dart';
import 'package:evox_app/features/mytools/presentation/my_tools_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

ToolPackageInfo _tool(String name, {bool enabled = true}) => ToolPackageInfo(
      name: name,
      title: 'Wiki',
      version: '1.0.0',
      kind: 'open_url',
      audience: 'all',
      enabled: enabled,
      description: 'Searches Wikipedia.',
      source: 'personal',
      versions: const ['1.0.0'],
    );

class _FakeRepo implements MyToolsRepository {
  _FakeRepo({this.checkError});

  final AppException? checkError;
  final rows = <ToolPackageInfo>[_tool('my_wiki')];
  final installed = <Map<String, dynamic>>[];
  final removed = <String>[];
  final switched = <String, bool>{};

  @override
  Future<List<ToolPackageInfo>> tools() async => List.of(rows);

  @override
  Future<void> check(Map<String, dynamic> manifest) async {
    if (checkError != null) throw checkError!;
  }

  @override
  Future<MyToolInstall> install(Map<String, dynamic> manifest) async {
    installed.add(manifest);
    final tool = _tool(manifest['name'] as String);
    rows.add(tool);
    return MyToolInstall('created', tool);
  }

  @override
  Future<ToolPackageInfo> setEnabled(String name, bool enabled) async {
    switched[name] = enabled;
    return _tool(name, enabled: enabled);
  }

  @override
  Future<void> remove(String name) async {
    removed.add(name);
    rows.removeWhere((t) => t.name == name);
  }
}

Widget _app(MyToolsRepository repo) => ProviderScope(
      overrides: [
        initialServerUrlProvider.overrideWithValue('http://localhost:8000'),
        myToolsRepositoryProvider.overrideWithValue(repo),
      ],
      child: const MaterialApp(home: MyToolsPage()),
    );

void main() {
  testWidgets('lists my tools and switches one off', (tester) async {
    final repo = _FakeRepo();
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();
    expect(find.text('Wiki'), findsOneWidget);
    await tester.tap(find.byKey(const Key('mytool-my_wiki')));
    await tester.pumpAndSettle();
    expect(repo.switched, {'my_wiki': false});
  });

  testWidgets('the add dialog starts with a sample and installs it', (tester) async {
    final repo = _FakeRepo();
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('mytools-add')));
    await tester.pumpAndSettle();
    expect(find.textContaining('evox-tool/1'), findsOneWidget);
    await tester.tap(find.text('Install'));
    await tester.pumpAndSettle();
    expect(repo.installed.single['name'], 'my_wiki');
  });

  testWidgets('a rejected tool shows the server message and is not installed', (tester) async {
    final repo = _FakeRepo(
      checkError: const AppException('personal_secret', 'No server keys allowed.'),
    );
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('mytools-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check'));
    await tester.pumpAndSettle();
    expect(find.text('No server keys allowed.'), findsOneWidget);
    expect(repo.installed, isEmpty);
  });

  testWidgets('delete asks first, then removes', (tester) async {
    final repo = _FakeRepo();
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('mytool-delete-my_wiki')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('মুছুন'));
    await tester.pumpAndSettle();
    expect(repo.removed, ['my_wiki']);
  });
}
