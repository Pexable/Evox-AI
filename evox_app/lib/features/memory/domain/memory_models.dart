/// One thing EVOX remembers about the user.
///
/// [isConfirmed] false = a suggestion waiting for the user's review. It is
/// NOT used in chats until the user approves it.
class MemoryItem {
  const MemoryItem({
    required this.id,
    required this.category,
    required this.title,
    required this.content,
    required this.source,
    required this.isConfirmed,
  });

  factory MemoryItem.fromJson(Map<String, dynamic> json) => MemoryItem(
        id: json['id'] as int,
        category: (json['category'] as String?) ?? 'preference',
        title: (json['title'] as String?) ?? '',
        content: (json['content'] as String?) ?? '',
        source: (json['source'] as String?) ?? 'manual',
        isConfirmed: (json['is_confirmed'] as bool?) ?? true,
      );

  final int id;
  final String category; // preference | dislike | project | note
  final String title;
  final String content;
  final String source; // manual | chat_learned | ai_suggested
  final bool isConfirmed;
}
