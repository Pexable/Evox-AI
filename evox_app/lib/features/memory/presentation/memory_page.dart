import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/app_exception.dart';
import '../../../core/providers.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/memory_models.dart';
import '../domain/memory_repository.dart';

const _categoryLabels = {
  'preference': 'পছন্দ',
  'dislike': 'অপছন্দ',
  'project': 'প্রজেক্ট',
  'note': 'নোট',
  'lesson': 'শেখানো',
};

class MemoryPage extends ConsumerStatefulWidget {
  const MemoryPage({super.key});

  @override
  ConsumerState<MemoryPage> createState() => _MemoryPageState();
}

class _MemoryPageState extends ConsumerState<MemoryPage> {
  bool _loading = true;
  String? _error;
  String _filter = 'all';
  bool _learning = true;
  List<MemoryItem> _items = const [];

  MemoryRepository get _repo => ref.read(memoryRepositoryProvider);

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _handleAuth(AppException e) async {
    if (e.isAuthProblem) {
      await ref.read(authControllerProvider.notifier).sessionEnded(e.message);
    }
  }

  Future<void> _load({bool quiet = false}) async {
    if (!quiet) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final items = await _repo.list();
      final learning = await _repo.learningEnabled();
      if (!mounted) return;
      setState(() {
        _items = items;
        _learning = learning;
        _loading = false;
        _error = null;
      });
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
      await _handleAuth(e);
    }
  }

  /// Runs one change, shows the server's message if it fails, then reloads.
  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } on AppException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
      await _handleAuth(e);
      return;
    }
    await _load(quiet: true);
  }

  Future<void> _toggleLearning(bool value) async {
    setState(() => _learning = value);
    try {
      await _repo.setLearningEnabled(value);
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() => _learning = !value);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
      await _handleAuth(e);
    }
  }

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('সব মেমোরি মুছবেন?'),
        content: const Text('সেভ করা আর পর্যালোচনার সব তথ্য মুছে যাবে। এটা ফেরানো যায় না।'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('না'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('হ্যাঁ, মুছুন'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _run(() => _repo.deleteAll());
    }
  }

  Future<void> _openEditor({MemoryItem? existing}) async {
    var category = existing?.category ?? 'preference';
    final titleController = TextEditingController(text: existing?.title ?? '');
    final contentController =
        TextEditingController(text: existing?.content ?? '');

    final shouldSave = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(
            existing == null ? 'নতুন মেমোরি যোগ করুন' : 'মেমোরি ঠিক করুন',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: category,
                  decoration: const InputDecoration(labelText: 'ধরন'),
                  items: [
                    for (final e in _categoryLabels.entries)
                      DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => category = value);
                    }
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(labelText: 'শিরোনাম'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: contentController,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'বিস্তারিত'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('বাতিল'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('সেভ'),
            ),
          ],
        ),
      ),
    );

    final title = titleController.text.trim();
    final content = contentController.text.trim();
    if (shouldSave != true || title.isEmpty || content.isEmpty) return;

    if (existing == null) {
      await _run(
        () => _repo.add(category: category, title: title, content: content),
      );
    } else {
      await _run(
        () => _repo.update(
          existing.id,
          category: category,
          title: title,
          content: content,
        ),
      );
    }
  }

  String _sourceLabel(MemoryItem m) {
    switch (m.source) {
      case 'chat_learned':
        return 'চ্যাটে আপনি বলেছিলেন';
      case 'ai_suggested':
        return m.isConfirmed ? 'আপনি অনুমোদন করেছেন' : 'AI অনুমান করেছে';
      default:
        return 'আপনি যোগ করেছেন';
    }
  }

  Widget _card(MemoryItem m, {required bool review}) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(m.title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(m.content),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                Chip(
                  label: Text(_categoryLabels[m.category] ?? 'নোট'),
                  visualDensity: VisualDensity.compact,
                ),
                Chip(
                  label: Text(_sourceLabel(m)),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: review
                  ? [
                      TextButton(
                        onPressed: () => _run(
                          () => _repo.update(m.id, isConfirmed: true),
                        ),
                        child: const Text('ঠিক আছে'),
                      ),
                      TextButton(
                        onPressed: () => _openEditor(existing: m),
                        child: const Text('ঠিক করুন'),
                      ),
                      TextButton(
                        onPressed: () => _run(() => _repo.delete(m.id)),
                        child: const Text('বাদ দিন'),
                      ),
                    ]
                  : [
                      IconButton(
                        tooltip: 'ঠিক করুন',
                        icon: const Icon(Icons.edit),
                        onPressed: () => _openEditor(existing: m),
                      ),
                      IconButton(
                        tooltip: 'মুছুন',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _run(() => _repo.delete(m.id)),
                      ),
                    ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _savedTab(List<MemoryItem> saved) {
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              for (final f in [
                ('all', 'সব'),
                ..._categoryLabels.entries.map((e) => (e.key, e.value)),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(f.$2),
                    selected: _filter == f.$1,
                    onSelected: (_) => setState(() => _filter = f.$1),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: saved.isEmpty
              ? const Center(child: Text('এখনো কোনো মেমোরি সেভ করা নেই।'))
              : ListView.builder(
                  itemCount: saved.length,
                  itemBuilder: (_, i) => _card(saved[i], review: false),
                ),
        ),
      ],
    );
  }

  Widget _reviewTab(List<MemoryItem> review) {
    if (review.isEmpty) {
      return const Center(child: Text('পর্যালোচনার জন্য কিছু নেই।'));
    }
    return ListView(
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            'EVOX এগুলো আপনার কথা থেকে অনুমান করেছে। "ঠিক আছে" চাপার আগে এগুলো কোনো চ্যাটে ব্যবহার হবে না।',
          ),
        ),
        for (final m in review) _card(m, review: true),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // If the session ends (e.g. suspended), go back to the sign-in screen.
    ref.listen(authControllerProvider, (previous, next) {
      if (next.status != AuthStatus.authenticated) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    });

    final confirmed = _items.where((m) => m.isConfirmed).toList();
    final saved = confirmed
        .where((m) => _filter == 'all' || m.category == _filter)
        .toList();
    final review = _items.where((m) => !m.isConfirmed).toList();

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('AI মেমোরি'),
          actions: [
            IconButton(
              tooltip: 'Reload',
              onPressed: _load,
              icon: const Icon(Icons.refresh),
            ),
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'clear') _confirmClear();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'clear', child: Text('সব মেমোরি মুছুন')),
              ],
            ),
          ],
          bottom: TabBar(
            tabs: [
              Tab(text: 'সেভ করা (${confirmed.length})'),
              Tab(text: 'পর্যালোচনা (${review.length})'),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton(
          tooltip: 'Add',
          onPressed: () => _openEditor(),
          child: const Icon(Icons.add),
        ),
        body: Column(
          children: [
            SwitchListTile(
              title: const Text('চ্যাট থেকে শিখুন'),
              subtitle: const Text(
                'বন্ধ করলে EVOX নতুন কিছু শিখবে না। আগের সেভ করা তথ্য আপনি নিজে মুছবেন।',
              ),
              value: _learning,
              onChanged: _loading ? null : _toggleLearning,
            ),
            const Divider(height: 1),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(child: Text(_error!))
                      : TabBarView(
                          children: [_savedTab(saved), _reviewTab(review)],
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
