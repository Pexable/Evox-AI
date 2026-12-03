import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';

class MemoryItem {
  final int id;
  final String category;
  final String title;
  final String content;
  final String source;
  final bool isConfirmed;

  const MemoryItem({
    required this.id,
    required this.category,
    required this.title,
    required this.content,
    required this.source,
    required this.isConfirmed,
  });

  factory MemoryItem.fromJson(Map<String, dynamic> json) {
    return MemoryItem(
      id: json['id'] as int,
      category: (json['category'] as String?) ?? 'preference',
      title: (json['title'] as String?) ?? '',
      content: (json['content'] as String?) ?? '',
      source: (json['source'] as String?) ?? 'manual',
      isConfirmed: (json['is_confirmed'] as bool?) ?? true,
    );
  }
}

class MemoryPage extends ConsumerStatefulWidget {
  const MemoryPage({super.key});

  @override
  ConsumerState<MemoryPage> createState() => _MemoryPageState();
}

class _MemoryPageState extends ConsumerState<MemoryPage> {
  bool _loading = true;
  String? _error;
  String _selectedCategory = 'all';
  List<MemoryItem> _items = const [];

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadMemories);
  }

  Future<void> _loadMemories() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final api = ref.read(apiClientProvider);
      final endpoint = _selectedCategory == 'all'
          ? '/api/v1/memories'
          : '/api/v1/memories?category=$_selectedCategory';
      final response = await api.get(endpoint);
      final rawList = (response as List<dynamic>? ?? const []);
      final parsed = rawList
          .map((row) => MemoryItem.fromJson(row as Map<String, dynamic>))
          .toList();

      if (!mounted) return;
      setState(() {
        _items = parsed;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _openEditor({MemoryItem? existing}) async {
    String category = existing?.category ?? 'preference';
    final titleController = TextEditingController(text: existing?.title ?? '');
    final contentController = TextEditingController(text: existing?.content ?? '');

    final shouldSave = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(existing == null ? 'নতুন মেমোরি যোগ করুন' : 'মেমোরি এডিট করুন'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: category,
                  decoration: const InputDecoration(labelText: 'ধরন'),
                  items: const [
                    DropdownMenuItem(value: 'preference', child: Text('পছন্দ')),
                    DropdownMenuItem(value: 'dislike', child: Text('অপছন্দ')),
                    DropdownMenuItem(value: 'project', child: Text('প্রজেক্ট')),
                    DropdownMenuItem(value: 'note', child: Text('নোট')),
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

    if (shouldSave != true) return;

    final title = titleController.text.trim();
    final content = contentController.text.trim();
    if (title.isEmpty || content.isEmpty) return;

    final api = ref.read(apiClientProvider);
    if (existing == null) {
      await api.post(
        '/api/v1/memories',
        body: {
          'category': category,
          'title': title,
          'content': content,
          'is_confirmed': true,
        },
      );
    } else {
      await api.patch(
        '/api/v1/memories/${existing.id}',
        body: {
          'category': category,
          'title': title,
          'content': content,
          'is_confirmed': true,
        },
      );
    }

    await _loadMemories();
  }

  Future<void> _deleteMemory(MemoryItem item) async {
    final api = ref.read(apiClientProvider);
    await api.delete('/api/v1/memories/${item.id}');
    await _loadMemories();
  }

  @override
  Widget build(BuildContext context) {
    const filters = [
      ('all', 'সব'),
      ('preference', 'পছন্দ'),
      ('dislike', 'অপছন্দ'),
      ('project', 'প্রজেক্ট'),
      ('note', 'নোট'),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('AI মেমোরি'),
        actions: [
          IconButton(
            onPressed: _loadMemories,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openEditor(),
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                for (final filter in filters)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(filter.$2),
                      selected: _selectedCategory == filter.$1,
                      onSelected: (_) {
                        setState(() => _selectedCategory = filter.$1);
                        _loadMemories();
                      },
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(child: Text(_error!))
                    : _items.isEmpty
                        ? const Center(child: Text('এখনো কোনো মেমোরি যুক্ত করা হয়নি।'))
                        : ListView.builder(
                            itemCount: _items.length,
                            itemBuilder: (ctx, index) {
                              final item = _items[index];
                              return Card(
                                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                child: ListTile(
                                  title: Text(item.title),
                                  subtitle: Text('${item.content}\nধরন: ${item.category}'),
                                  isThreeLine: true,
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: const Icon(Icons.edit),
                                        onPressed: () => _openEditor(existing: item),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.delete_outline),
                                        onPressed: () => _deleteMemory(item),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }
}
