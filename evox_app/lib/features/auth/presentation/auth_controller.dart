import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/providers.dart';
import '../domain/app_user.dart';

enum AuthStatus { unknown, unauthenticated, authenticated }

class AuthState {
  const AuthState({
    this.status = AuthStatus.unknown,
    this.user,
    this.error,
    this.busy = false,
  });

  final AuthStatus status;
  final AppUser? user;
  final String? error;
  final bool busy;
}

class AuthController extends Notifier<AuthState> {
  @override
  AuthState build() {
    Future<void>.microtask(_restore);
    return const AuthState();
  }

  Future<void> _restore() async {
    try {
      final user = await ref.read(authRepositoryProvider).restoreSession();
      state = user == null
          ? const AuthState(status: AuthStatus.unauthenticated)
          : AuthState(status: AuthStatus.authenticated, user: user);
    } on AppException catch (e) {
      state = AuthState(status: AuthStatus.unauthenticated, error: e.message);
    }
  }

  Future<void> signIn(String email, String password) =>
      _run(() => ref.read(authRepositoryProvider).login(email, password));

  Future<void> register(String email, String password) =>
      _run(() => ref.read(authRepositoryProvider).register(email, password));

  Future<void> _run(Future<AppUser> Function() action) async {
    state = const AuthState(status: AuthStatus.unauthenticated, busy: true);
    try {
      final user = await action();
      state = AuthState(status: AuthStatus.authenticated, user: user);
    } on AppException catch (e) {
      state = AuthState(status: AuthStatus.unauthenticated, error: e.message);
    }
  }

  Future<void> signOut() async {
    await ref.read(authRepositoryProvider).logout();
    state = const AuthState(status: AuthStatus.unauthenticated);
  }

  /// Called when the server says the session is no longer valid.
  Future<void> sessionEnded(String message) async {
    await ref.read(tokenStorageProvider).clearTokens();
    state = AuthState(status: AuthStatus.unauthenticated, error: message);
  }

  Future<void> changeServerUrl(String url) async {
    final clean = url.trim();
    if (clean.isEmpty) return;
    await ref.read(tokenStorageProvider).saveServerUrl(clean);
    ref.read(serverUrlProvider.notifier).state = clean;
  }
}

final authControllerProvider =
    NotifierProvider<AuthController, AuthState>(AuthController.new);
