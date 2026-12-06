import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../domain/admin_models.dart';
import 'admin_common.dart';

/// Owner-only: install, switch on/off, upgrade, roll back and remove extra tools.
///
/// A tool is a small JSON file (format `evox-tool/1`, see docs/PLUGINS.md). It is only data:
/// the server checks it and never runs code from it.
class ToolsTab extends ConsumerWidget {
  const ToolsTab({super.key});

  Future<void> _install(BuildContext context, WidgetRef ref) async {
    final manifest = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => const InstallToolDialog(),
    );
    if (manifest == null || !context.mounted) return;
    String? outcome;
    final done = await runAdminAction(context, ref, () async {
      final result = await ref.read(adminRepositoryProvider).installTool(manifest);
      outcome = '${result.tool.title} ${result.tool.version}: ${result.outcome}';
    });
    if (!done) return;
    ref.invalidate(adminToolsProvider);
    if (context.mounted && outcome != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(outcome!)));
    }
  }

  Future<void> _toggle(
    BuildContext context,
    WidgetRef ref,
    ToolPackageInfo tool,
    bool enabled,
  ) async {
    final done = await runAdminAction(
      context,
      ref,
      () => ref.read(adminRepositoryProvider).setToolEnabled(tool.name, enabled),
    );
    if (done) ref.invalidate(adminToolsProvider);
  }

  Future<void> _details(
    BuildContext context,
    WidgetRef ref,
    ToolPackageInfo tool,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => _ToolDetails(
        tool: tool,
        onRollback: (version) async {
          Navigator.of(sheetContext).pop();
          final done = await runAdminAction(
            context,
            ref,
            () => ref.read(adminRepositoryProvider).rollbackTool(tool.name, version),
            success: '${tool.title}: back to $version',
          );
          if (done) ref.invalidate(adminToolsProvider);
        },
        onDelete: () async {
          Navigator.of(sheetContext).pop();
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Remove this tool?'),
              content: Text(
                '${tool.title} and all its saved versions will be deleted. '
                'To keep it but stop using it, switch it off instead.',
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
            () => ref.read(adminRepositoryProvider).deleteTool(tool.name),
            success: 'Removed ${tool.title}',
          );
          if (done) ref.invalidate(adminToolsProvider);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tools = ref.watch(adminToolsProvider);
    return tools.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => ErrorRetry(
        message: errorText(e),
        onRetry: () => ref.invalidate(adminToolsProvider),
      ),
      data: (list) => RefreshIndicator(
        onRefresh: () async => ref.refresh(adminToolsProvider.future),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12),
          children: [
            FilledButton.icon(
              onPressed: () => _install(context, ref),
              icon: const Icon(Icons.extension),
              label: const Text('Install a tool'),
            ),
            const SizedBox(height: 8),
            if (list.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No extra tools yet. Paste a tool file (JSON) to add one, or put '
                  'a *.evoxtool.json file in backend/tool_packs and restart the server.',
                  textAlign: TextAlign.center,
                ),
              ),
            for (final tool in list)
              Card(
                child: ListTile(
                  onTap: () => _details(context, ref, tool),
                  title: Text('${tool.title}  •  v${tool.version}'),
                  subtitle: Text(
                    '${tool.name}\n${tool.kindLabel}'
                    '${tool.audience == 'admin' ? '  •  owner only' : ''}',
                  ),
                  isThreeLine: true,
                  trailing: Switch(
                    value: tool.enabled,
                    onChanged: (value) => _toggle(context, ref, tool, value),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ToolDetails extends StatelessWidget {
  const _ToolDetails({
    required this.tool,
    required this.onRollback,
    required this.onDelete,
  });

  final ToolPackageInfo tool;
  final void Function(String version) onRollback;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tool.title, style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text('${tool.name}  •  ${tool.kindLabel}'),
            const SizedBox(height: 8),
            Text(tool.description),
            const SizedBox(height: 16),
            Text('Versions', style: theme.textTheme.titleMedium),
            for (final version in tool.versions)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(version),
                subtitle: version == tool.version ? const Text('In use') : null,
                trailing: version == tool.version
                    ? const Icon(Icons.check_circle)
                    : TextButton(
                        onPressed: () => onRollback(version),
                        child: const Text('Use this'),
                      ),
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline),
              label: const Text('Remove tool'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks for the tool file text. "Check" tests it on the server without installing.
class InstallToolDialog extends ConsumerStatefulWidget {
  const InstallToolDialog({
    super.key,
    this.title = 'Install a tool',
    this.initialText = '',
    this.check,
  });

  final String title;
  final String initialText;

  /// How to check the file with the server. Default: the owner's (admin) check.
  final Future<void> Function(Map<String, dynamic> manifest)? check;

  @override
  ConsumerState<InstallToolDialog> createState() => _InstallToolDialogState();
}

class _InstallToolDialogState extends ConsumerState<InstallToolDialog> {
  late final _text = TextEditingController(text: widget.initialText);
  String? _error;
  String? _info;
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Map<String, dynamic>? _parse() {
    try {
      final decoded = jsonDecode(_text.text);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {
      // fall through to the message below
    }
    setState(() {
      _info = null;
      _error = 'This is not a valid JSON tool file. Paste the whole file text.';
    });
    return null;
  }

  Future<void> _check() async {
    final manifest = _parse();
    if (manifest == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      final check = widget.check;
      if (check != null) {
        await check(manifest);
      } else {
        await ref.read(adminRepositoryProvider).checkTool(manifest);
      }
      if (!mounted) return;
      setState(() => _info = 'The file is valid. You can install it.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _install() {
    final manifest = _parse();
    if (manifest != null) Navigator.of(context).pop(manifest);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _text,
              minLines: 8,
              maxLines: 14,
              keyboardType: TextInputType.multiline,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: 'Tool file (JSON)',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (_info != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_info!),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _busy ? null : _check,
          child: const Text('Check'),
        ),
        FilledButton(
          onPressed: _busy ? null : _install,
          child: const Text('Install'),
        ),
      ],
    );
  }
}
