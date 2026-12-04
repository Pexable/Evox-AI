import 'package:evox_app/core/error/app_exception.dart';
import 'package:evox_app/core/providers.dart';
import 'package:evox_app/features/auth/domain/app_user.dart';
import 'package:evox_app/features/auth/domain/auth_repository.dart';
import 'package:evox_app/features/memory/domain/memory_models.dart';
import 'package:evox_app/features/memory/domain/memory_repository.dart';
import 'package:evox_app/features/memory/presentation/memory_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeMemoryRepository implements MemoryRepository {
  final items = <MemoryItem>[
    const MemoryItem(
      id: 1,
      category: 'preference',
      title: 'Short answers',
      content: 'Likes short answers',
      source: 'manual',
      isConfirmed: true,
    ),
    const MemoryItem(
      id: 2,
      category: 'dislike',
      title: 'Long intros',
      content: 'Dislikes long introductions',
      source: 'ai_suggested',
      isConfirmed: false,
    ),
  ];
  bool learning = true;
  bool deletedAll = false;

  @override
  Future<List<MemoryItem>> list() async => List.of(items);

  @override
  Future<void> add({
    required String category,
    required String title,
    required String content,
  }) async {
    if (content.contains('password')) {
      throw const AppException('memory_sensitive', 'EVOX does not store secrets.');
    }
    items.add(
      MemoryItem(
        id: 99,
        category: category,
        title: title,
        content: content,
        source: 'manual',
        isConfirmed: true,
      ),
    );
  }

  @override
  Future<void> update(
    int id, {
    String? category,
    String? title,
    String? content,
    bool? isConfirmed,
  }) async {
    final i = items.indexWhere((m) => m.id == id);
    final old = items[i];
    items[i] = MemoryItem(
      id: old.id,
      category: category ?? old.category,
      title: title ?? old.title,
      content: content ?? old.content,
      source: old.source,
      isConfirmed: isConfirmed ?? old.isConfirmed,
    );
  }

  @override
  Future<void> delete(int id) async => items.removeWhere((m) => m.id == id);

  @override
  Future<void> deleteAll() async {
    deletedAll = true;
    items.clear();
  }

  @override
  Future<bool> learningEnabled() async => learning;

  @override
  Future<void> setLearningEnabled(bool enabled) async => learning = enabled;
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

Widget _app(MemoryRepository repo) => ProviderScope(
      overrides: [
        initialServerUrlProvider.overrideWithValue('http://localhost:8000'),
        authRepositoryProvider.overrideWithValue(_SignedInRepository()),
        memoryRepositoryProvider.overrideWithValue(repo),
      ],
      child: const MaterialApp(home: MemoryPage()),
    );

void main() {
  testWidgets('saved tab shows confirmed items, review tab shows suggestions',
      (tester) async {
    await tester.pumpWidget(_app(_FakeMemoryRepository()));
    await tester.pumpAndSettle();

    expect(find.text('Short answers'), findsOneWidget);
    expect(find.text('Long intros'), findsNothing);

    await tester.tap(find.text('পর্যালোচনা (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Long intros'), findsOneWidget);
  });

  testWidgets('approving a suggestion moves it to saved', (tester) async {
    final repo = _FakeMemoryRepository();
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.text('পর্যালোচনা (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ঠিক আছে'));
    await tester.pumpAndSettle();

    expect(repo.items.firstWhere((m) => m.id == 2).isConfirmed, isTrue);
    expect(find.text('সেভ করা (2)'), findsOneWidget);
    expect(find.text('পর্যালোচনা (0)'), findsOneWidget);
  });

  testWidgets('deleting a saved item removes it', (tester) async {
    final repo = _FakeMemoryRepository();
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('মুছুন'));
    await tester.pumpAndSettle();

    expect(repo.items.any((m) => m.id == 1), isFalse);
    expect(find.text('Short answers'), findsNothing);
  });

  testWidgets('learning switch is sent to the server', (tester) async {
    final repo = _FakeMemoryRepository();
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(repo.learning, isFalse);
  });

  testWidgets('shows the server message when a secret is rejected',
      (tester) async {
    await tester.pumpWidget(_app(_FakeMemoryRepository()));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Add'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'wifi');
    await tester.enterText(fields.at(1), 'my password is x');
    await tester.tap(find.text('সেভ'));
    await tester.pumpAndSettle();

    expect(find.text('EVOX does not store secrets.'), findsOneWidget);
  });

  testWidgets('delete all asks first, then clears', (tester) async {
    final repo = _FakeMemoryRepository();
    await tester.pumpWidget(_app(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('সব মেমোরি মুছুন'));
    await tester.pumpAndSettle();
    expect(repo.deletedAll, isFalse);

    await tester.tap(find.text('হ্যাঁ, মুছুন'));
    await tester.pumpAndSettle();
    expect(repo.deletedAll, isTrue);
  });
}
