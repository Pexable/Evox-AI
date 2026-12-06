import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../admin/domain/admin_models.dart';
import '../../admin/presentation/admin_common.dart';
import '../../admin/presentation/tools_tab.dart';

final myToolsProvider = FutureProvider.autoDispose<List<ToolPackageInfo>>(
  (ref) => ref.watch(myToolsRepositoryProvider).tools(),
);

/// A small example tool the user can edit: opens a Bangla Wikipedia search.
const sampleToolJson = '''{
  "schema": "evox-tool/1",
  "name": "my_wiki",
  "version": "1.0.0",
  "title": "আমার উইকি",
  "description": "Searches Bangla Wikipedia for a topic. Use when the user wants to read about something.",
  "kind": "open_url",
  "input": { "name": "topic", "description": "the topic to search" },
  "open_url": { "template": "https://bn.wikipedia.org/w/index.php?search={input}" }
}''';

/// Every user can add tools for their own account. They are private: only you can use them.
class MyToolsPage extends ConsumerWidget {
  const MyToolsPage({super.key});

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(myToolsRepositoryProvider);
    final manifest = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => InstallToolDialog(
        title: 'নতুন টুল যোগ করুন',
        initialText: sampleToolJson,
        check: repo.check,
      ),
    );
    if (manifest == null || !context.mounted) return;
    String? message;
    final done = await runAdminAction(context, ref, () async {
      final result = await repo.install(manifest);
      message = '${result.tool.title}: ${result.outcome}';
    });
    if (!done) return;
    ref.invalidate(myToolsProvider);
    if (context.mounted && message != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message!)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tools = ref.watch(myToolsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('আমার টুল')),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('mytools-add'),
        onPressed: () => _add(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('টুল যোগ করুন'),
      ),
      body: tools.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorRetry(
          message: errorText(e),
          onRetry: () => ref.invalidate(myToolsProvider),
        ),
        data: (list) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            const Text(
              'এখানে যোগ করা টুল শুধু আপনার অ্যাকাউন্টে কাজ করবে, অন্য কেউ দেখবে না। '
              'টুল হলো একটা ছোট JSON ফাইল (নমুনা দেখতে নিচের বোতাম চাপুন)। '
              'নিরাপত্তার জন্য ব্যক্তিগত টুল সার্ভারের গোপন key ব্যবহার করতে পারে না, '
              'শুধু পাবলিক ইন্টারনেট ঠিকানা ডাকতে পারে।',
            ),
            const SizedBox(height: 12),
            if (list.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: Text('এখনও কোনো টুল যোগ করা হয়নি।')),
              ),
            for (final tool in list)
              Card(
                child: SwitchListTile(
                  key: Key('mytool-${tool.name}'),
                  title: Text(tool.title),
                  subtitle: Text('${tool.name} · ${tool.kind}\n${tool.description}'),
                  isThreeLine: true,
                  value: tool.enabled,
                  secondary: IconButton(
                    key: Key('mytool-delete-${tool.name}'),
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('টুলটা মুছবেন?'),
                          content: Text('"${tool.title}" মুছে যাবে।'),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.of(ctx).pop(false),
                              child: const Text('না'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.of(ctx).pop(true),
                              child: const Text('মুছুন'),
                            ),
                          ],
                        ),
                      );
                      if (ok != true || !context.mounted) return;
                      final done = await runAdminAction(
                        context,
                        ref,
                        () => ref.read(myToolsRepositoryProvider).remove(tool.name),
                      );
                      if (done) ref.invalidate(myToolsProvider);
                    },
                  ),
                  onChanged: (value) async {
                    final done = await runAdminAction(
                      context,
                      ref,
                      () => ref
                          .read(myToolsRepositoryProvider)
                          .setEnabled(tool.name, value),
                    );
                    if (done) ref.invalidate(myToolsProvider);
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
