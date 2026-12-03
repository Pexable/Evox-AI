import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../domain/admin_models.dart';
import 'admin_common.dart';

class InvitesTab extends ConsumerWidget {
  const InvitesTab({super.key});

  Future<void> _invite(BuildContext context, WidgetRef ref) async {
    final result = await showDialog<_InviteRequest>(
      context: context,
      builder: (_) => const _InviteDialog(),
    );
    if (result == null || !context.mounted) return;
    final done = await runAdminAction(
      context,
      ref,
      () => ref
          .read(adminRepositoryProvider)
          .invite(result.email, note: result.note),
      success: 'Invited ${result.email}',
    );
    if (done) ref.invalidate(adminInvitesProvider);
  }

  Future<void> _remove(
    BuildContext context,
    WidgetRef ref,
    AllowedEmail item,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove invitation?'),
        content: Text(
          '${item.email} will no longer be able to register. If this person '
          'already has an account, it will be suspended.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final done = await runAdminAction(
      context,
      ref,
      () => ref.read(adminRepositoryProvider).removeInvite(item.email),
      success: 'Removed ${item.email}',
    );
    if (done) {
      ref.invalidate(adminInvitesProvider);
      ref.invalidate(adminUsersProvider);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final invites = ref.watch(adminInvitesProvider);
    return invites.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => ErrorRetry(
        message: errorText(e),
        onRetry: () => ref.invalidate(adminInvitesProvider),
      ),
      data: (list) => RefreshIndicator(
        onRefresh: () async => ref.refresh(adminInvitesProvider.future),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12),
          children: [
            FilledButton.icon(
              onPressed: () => _invite(context, ref),
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Invite an email'),
            ),
            const SizedBox(height: 8),
            if (list.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No invitations yet. Only invited emails can create an account.',
                  textAlign: TextAlign.center,
                ),
              ),
            for (final item in list)
              Card(
                child: ListTile(
                  title: Text(item.email),
                  subtitle: (item.note == null || item.note!.isEmpty)
                      ? null
                      : Text(item.note!),
                  trailing: IconButton(
                    tooltip: 'Remove',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _remove(context, ref, item),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _InviteRequest {
  const _InviteRequest(this.email, this.note);

  final String email;
  final String? note;
}

class _InviteDialog extends StatefulWidget {
  const _InviteDialog();

  @override
  State<_InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends State<_InviteDialog> {
  final _email = TextEditingController();
  final _note = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _note.dispose();
    super.dispose();
  }

  void _add() {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      setState(() => _error = 'Enter a valid email');
      return;
    }
    final note = _note.text.trim();
    Navigator.of(context).pop(_InviteRequest(email, note.isEmpty ? null : note));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Invite someone'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(
                labelText: 'Email',
                border: const OutlineInputBorder(),
                errorText: _error,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _add, child: const Text('Add')),
      ],
    );
  }
}
