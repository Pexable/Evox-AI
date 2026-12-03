import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'admin_common.dart';

class ActivityTab extends ConsumerWidget {
  const ActivityTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audit = ref.watch(adminAuditProvider);
    return audit.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => ErrorRetry(
        message: errorText(e),
        onRetry: () => ref.invalidate(adminAuditProvider),
      ),
      data: (list) => RefreshIndicator(
        onRefresh: () async => ref.refresh(adminAuditProvider.future),
        child: list.isEmpty
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: const [
                  Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('No activity yet.', textAlign: TextAlign.center),
                  ),
                ],
              )
            : ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(12),
                itemCount: list.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final entry = list[index];
                  final who = entry.target == null
                      ? entry.actorEmail
                      : '${entry.actorEmail} -> ${entry.target}';
                  return ListTile(
                    dense: true,
                    title: Text(entry.action),
                    subtitle: Text(
                      entry.detail == null ? who : '$who\n${entry.detail}',
                    ),
                    trailing: Text('${entry.shortTime} UTC'),
                  );
                },
              ),
      ),
    );
  }
}
