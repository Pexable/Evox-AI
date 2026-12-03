import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'admin_common.dart';

class SystemTab extends ConsumerWidget {
  const SystemTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final providers = ref.watch(adminProvidersProvider);
    return providers.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => ErrorRetry(
        message: errorText(e),
        onRetry: () => ref.invalidate(adminProvidersProvider),
      ),
      data: (list) => RefreshIndicator(
        onRefresh: () async => ref.refresh(adminProvidersProvider.future),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12),
          children: [
            Text('AI brains', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final p in list)
              Card(
                child: ListTile(
                  leading: Icon(
                    p.configured ? Icons.check_circle : Icons.error_outline,
                    color: p.configured ? Colors.green : Colors.orange,
                  ),
                  title: Text(p.name),
                  subtitle: Text(p.model ?? 'model not set'),
                  trailing: Text(p.configured ? 'Key set' : 'No key'),
                ),
              ),
            const SizedBox(height: 16),
            const Text(
              'API keys are stored only on the server (the .env file) and are '
              'never shown here. To use another AI later, add its key on the '
              'server; see docs/EXTENDING.md.',
            ),
          ],
        ),
      ),
    );
  }
}
