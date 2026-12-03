import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/error/app_exception.dart';
import '../../../core/providers.dart';
import '../../admin/presentation/admin_page.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../chat/presentation/chat_page.dart';
import '../domain/account_models.dart';

final meProvider = FutureProvider.autoDispose<MeInfo>(
  (ref) => ref.watch(accountRepositoryProvider).me(),
);

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  bool _pinging = false;

  Future<void> _handleAuthError(AppException e) async {
    if (e.isAuthProblem) {
      await ref.read(authControllerProvider.notifier).sessionEnded(e.message);
    }
  }

  Future<void> _ping() async {
    setState(() => _pinging = true);
    String message;
    try {
      final usage = await ref.read(accountRepositoryProvider).pingAgent();
      message =
          'Server replied OK. Requests used today: ${usage.requestsToday}/${usage.dailyRequestLimit}';
      ref.invalidate(meProvider);
    } on AppException catch (e) {
      message = e.message;
      await _handleAuthError(e);
      ref.invalidate(meProvider);
    }
    if (!mounted) return;
    setState(() => _pinging = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider);
    final isAdmin = me.valueOrNull?.user.isAdmin ?? false;

    ref.listen(meProvider, (previous, next) {
      final error = next.error;
      if (error is AppException) _handleAuthError(error);
    });

    return Scaffold(
      appBar: AppBar(
        title: const Text(AppConfig.appName),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: () => ref.read(authControllerProvider.notifier).signOut(),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => ref.refresh(meProvider.future),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            me.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => Text(
                e is AppException ? e.message : 'Something went wrong.',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              data: (info) => _AccountCard(info: info),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const ChatPage()),
                );
                ref.invalidate(meProvider);
              },
              icon: const Icon(Icons.chat_bubble_outline),
              label: const Text('Chat with EVOX AI'),
            ),
            if (isAdmin) ...[
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const AdminPage()),
                ),
                icon: const Icon(Icons.admin_panel_settings_outlined),
                label: const Text('Admin panel'),
              ),
            ],
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _pinging ? null : _ping,
              icon: const Icon(Icons.wifi_tethering),
              label: Text(_pinging
                  ? 'Testing...'
                  : 'Test server connection (uses 1 request)'),
            ),
            const SizedBox(height: 24),
            const Text(
              'Chat and the admin panel are live. Memory, voice and the '
              'planner arrive in the next phases.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({required this.info});

  final MeInfo info;

  @override
  Widget build(BuildContext context) {
    final usage = info.usage;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(info.user.email,
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                Chip(label: Text(info.user.isAdmin ? 'Owner / Admin' : 'User')),
                Chip(label: Text(info.user.status)),
              ],
            ),
            const SizedBox(height: 16),
            if (usage.unlimited) ...[
              Text('Requests today: ${usage.requestsToday} (no limit)'),
              const SizedBox(height: 4),
              Text('Tokens today: ${usage.tokensToday} (no limit)'),
            ] else ...[
              Text('Requests today: ${usage.requestsToday} / ${usage.dailyRequestLimit}'),
              const SizedBox(height: 4),
              LinearProgressIndicator(value: usage.requestFraction),
              const SizedBox(height: 12),
              Text('Tokens today: ${usage.tokensToday} / ${usage.dailyTokenLimit}'),
              const SizedBox(height: 4),
              LinearProgressIndicator(value: usage.tokenFraction),
            ],
          ],
        ),
      ),
    );
  }
}
