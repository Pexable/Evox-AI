import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../admin/presentation/admin_page.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../chat/presentation/chat_page.dart';
import '../../handsfree/presentation/handsfree_page.dart';
import '../../mytools/presentation/my_tools_page.dart';
import '../../locktest/presentation/lock_test_page.dart';
import '../../operator/presentation/operator_page.dart';
import '../../memory/presentation/memory_page.dart';
import '../domain/account_models.dart';

final accountSummaryProvider = FutureProvider.autoDispose<MeInfo>((ref) async {
  ref.watch(authControllerProvider);
  final repo = ref.watch(accountRepositoryProvider);
  return repo.me();
});

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summaryAsync = ref.watch(accountSummaryProvider);
    final authState = ref.watch(authControllerProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('EVOX AI'),
        actions: [
          IconButton(
            tooltip: 'রিফ্রেশ',
            onPressed: () => ref.invalidate(accountSummaryProvider),
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'লগআউট',
            onPressed: () => ref.read(authControllerProvider.notifier).signOut(),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(accountSummaryProvider);
          await ref.read(accountSummaryProvider.future);
        },
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            summaryAsync.when(
              loading: () => const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                ),
              ),
              error: (err, _) => Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'তথ্য লোড করা যায়নি',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      const SizedBox(height: 8),
                      Text(err.toString()),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: () => ref.invalidate(accountSummaryProvider),
                        child: const Text('আবার চেষ্টা করুন'),
                      ),
                    ],
                  ),
                ),
              ),
              data: (summary) {
                final usage = summary.usage;
                final reqLimit =
                    usage.unlimited ? '∞' : '${usage.dailyRequestLimit}';
                final tokLimit =
                    usage.unlimited ? '∞' : '${usage.dailyTokenLimit}';
                final isAdmin = summary.user.role.toLowerCase() == 'admin' ||
                    (authState.user?.role.toLowerCase() == 'admin');

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              summary.user.email,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 4),
                            Text('রোল: ${summary.user.role}'),
                            const SizedBox(height: 12),
                            Text(
                              'আজকের রিকোয়েস্ট: ${usage.requestsToday} / $reqLimit',
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'আজকের টোকেন: ${usage.tokensToday} / $tokLimit',
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const ChatPage()),
                        );
                      },
                      icon: const Icon(Icons.chat),
                      label: const Text('চ্যাট শুরু করুন'),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const HandsFreePage()),
                        );
                      },
                      icon: const Icon(Icons.record_voice_over),
                      label: const Text('হ্যান্ডস-ফ্রি ("Evox" বলে ডাকুন)'),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const LockTestPage()),
                        );
                      },
                      icon: const Icon(Icons.lock_open),
                      label: const Text('লক-স্ক্রিন টেস্ট'),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const OperatorPage()),
                        );
                      },
                      icon: const Icon(Icons.smart_toy_outlined),
                      label: const Text('EVOX Operator (ক্রোম চালানো)'),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const MyToolsPage()),
                        );
                      },
                      icon: const Icon(Icons.extension),
                      label: const Text('আমার টুল'),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const MemoryPage()),
                        );
                      },
                      icon: const Icon(Icons.psychology),
                      label: const Text('AI মেমোরি (পছন্দ/অপছন্দ)'),
                    ),
                    if (isAdmin) ...[
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => const AdminPage()),
                          );
                        },
                        icon: const Icon(Icons.admin_panel_settings),
                        label: const Text('অ্যাডমিন প্যানেল'),
                      ),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
