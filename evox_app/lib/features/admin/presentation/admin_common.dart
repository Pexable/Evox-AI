import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/providers.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/admin_models.dart';

final adminUsersProvider = FutureProvider.autoDispose<List<AdminUser>>(
  (ref) => ref.watch(adminRepositoryProvider).users(),
);

final adminInvitesProvider = FutureProvider.autoDispose<List<AllowedEmail>>(
  (ref) => ref.watch(adminRepositoryProvider).invites(),
);

final adminAuditProvider = FutureProvider.autoDispose<List<AuditEntry>>(
  (ref) => ref.watch(adminRepositoryProvider).audit(),
);

final adminProvidersProvider = FutureProvider.autoDispose<List<ProviderInfo>>(
  (ref) => ref.watch(adminRepositoryProvider).providers(),
);

final adminToolsProvider = FutureProvider.autoDispose<List<ToolPackageInfo>>(
  (ref) => ref.watch(adminRepositoryProvider).tools(),
);

String errorText(Object error) =>
    error is AppException ? error.message : 'Something went wrong.';

/// Runs [action]. Shows [success] (if given) or the server's error message.
/// Returns true when the action worked.
Future<bool> runAdminAction(
  BuildContext context,
  WidgetRef ref,
  Future<void> Function() action, {
  String? success,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await action();
    if (success != null) {
      messenger.showSnackBar(SnackBar(content: Text(success)));
    }
    return true;
  } on AppException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
    if (e.isAuthProblem) {
      await ref.read(authControllerProvider.notifier).sessionEnded(e.message);
    }
    return false;
  }
}

class ErrorRetry extends StatelessWidget {
  const ErrorRetry({super.key, required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}
