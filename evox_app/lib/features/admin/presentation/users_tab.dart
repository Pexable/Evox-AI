import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../domain/admin_models.dart';
import 'admin_common.dart';

class UsersTab extends ConsumerWidget {
  const UsersTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final users = ref.watch(adminUsersProvider);
    return users.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => ErrorRetry(
        message: errorText(e),
        onRetry: () => ref.invalidate(adminUsersProvider),
      ),
      data: (list) => RefreshIndicator(
        onRefresh: () async => ref.refresh(adminUsersProvider.future),
        child: ListView.separated(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12),
          itemCount: list.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (context, index) => _UserCard(user: list[index]),
        ),
      ),
    );
  }
}

class _UserCard extends ConsumerWidget {
  const _UserCard({required this.user});

  final AdminUser user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String usage = user.isAdmin
        ? 'No limits · ${user.requestsToday} requests today'
        : 'Requests ${user.requestsToday}/${user.dailyRequestLimit} · '
            'Tokens ${user.tokensToday}/${user.dailyTokenLimit}';

    return Card(
      child: ListTile(
        title: Text(user.email),
        subtitle: Text(usage),
        trailing: Chip(
          label: Text(
            user.isAdmin
                ? 'Owner'
                : (user.isSuspended ? 'Suspended' : 'Active'),
          ),
        ),
        onTap: user.isAdmin
            ? null
            : () async {
                final changed = await showDialog<bool>(
                  context: context,
                  builder: (_) => _UserDialog(user: user),
                );
                if (changed == true) ref.invalidate(adminUsersProvider);
              },
      ),
    );
  }
}

class _UserDialog extends ConsumerStatefulWidget {
  const _UserDialog({required this.user});

  final AdminUser user;

  @override
  ConsumerState<_UserDialog> createState() => _UserDialogState();
}

class _UserDialogState extends ConsumerState<_UserDialog> {
  late final TextEditingController _requests;
  late final TextEditingController _tokens;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _requests =
        TextEditingController(text: widget.user.dailyRequestLimit.toString());
    _tokens =
        TextEditingController(text: widget.user.dailyTokenLimit.toString());
  }

  @override
  void dispose() {
    _requests.dispose();
    _tokens.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action, String success) async {
    setState(() => _busy = true);
    final ok = await runAdminAction(context, ref, action, success: success);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.of(context).pop(true);
  }

  void _saveLimits() {
    final requests = int.tryParse(_requests.text.trim());
    final tokens = int.tryParse(_tokens.text.trim());
    if (requests == null || tokens == null || requests < 0 || tokens < 0) {
      setState(() => _error = 'Enter whole numbers (0 or more).');
      return;
    }
    setState(() => _error = null);
    _run(
      () => ref.read(adminRepositoryProvider).updateUser(
            widget.user.id,
            dailyRequestLimit: requests,
            dailyTokenLimit: tokens,
          ),
      'Limits saved',
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    return AlertDialog(
      title: Text(user.email),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Today: ${user.requestsToday} requests, '
                '${user.tokensToday} tokens'),
            const SizedBox(height: 16),
            TextField(
              controller: _requests,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Daily request limit',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _tokens,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Daily token limit',
                border: OutlineInputBorder(),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Close'),
        ),
        TextButton(
          onPressed: _busy
              ? null
              : () => _run(
                    () => ref
                        .read(adminRepositoryProvider)
                        .resetUsage(user.id),
                    'Today\'s usage reset',
                  ),
          child: const Text('Reset usage'),
        ),
        TextButton(
          onPressed: _busy
              ? null
              : () => _run(
                    () => ref.read(adminRepositoryProvider).updateUser(
                          user.id,
                          status: user.isSuspended ? 'active' : 'suspended',
                        ),
                    user.isSuspended ? 'User activated' : 'User suspended',
                  ),
          child: Text(user.isSuspended ? 'Activate' : 'Suspend'),
        ),
        FilledButton(
          onPressed: _busy ? null : _saveLimits,
          child: const Text('Save limits'),
        ),
      ],
    );
  }
}
