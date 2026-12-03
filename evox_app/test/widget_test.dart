import 'package:evox_app/app.dart';
import 'package:evox_app/core/providers.dart';
import 'package:evox_app/features/auth/domain/app_user.dart';
import 'package:evox_app/features/auth/domain/auth_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _SignedOutRepository implements AuthRepository {
  @override
  Future<AppUser?> restoreSession() async => null;

  @override
  Future<AppUser> login(String email, String password) =>
      throw UnimplementedError();

  @override
  Future<AppUser> register(String email, String password) =>
      throw UnimplementedError();

  @override
  Future<void> logout() async {}
}

void main() {
  testWidgets('shows the login screen when signed out', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialServerUrlProvider.overrideWithValue('http://localhost:8000'),
          authRepositoryProvider.overrideWithValue(_SignedOutRepository()),
        ],
        child: const EvoxApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('EVOX AI'), findsOneWidget);
    expect(find.text('Learn. Adapt. Evolve.'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
  });
}
