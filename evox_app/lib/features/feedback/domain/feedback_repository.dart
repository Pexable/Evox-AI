/// What the server did with a 👍/👎.
class FeedbackResult {
  const FeedbackResult({
    required this.rating,
    required this.lessonSaved,
    this.reason,
  });

  factory FeedbackResult.fromJson(Map<String, dynamic> json) => FeedbackResult(
        rating: json['rating'] as int,
        lessonSaved: (json['lesson_saved'] as bool?) ?? false,
        reason: json['reason'] as String?,
      );

  final int rating;

  /// True when a correction became a lesson EVOX will remember.
  final bool lessonSaved;

  /// Why a correction was not saved: `learning_off`, `sensitive`, `memory_full`, `duplicate`.
  final String? reason;
}

/// Teaching EVOX: rate an answer and say what the right answer would have been.
abstract class FeedbackRepository {
  /// [rating] is 1 (good) or -1 (bad). [correction] only matters for -1.
  Future<FeedbackResult> rate(int messageId, int rating, {String? correction});

  /// {message id: rating} of one chat, to show earlier 👍/👎 again.
  Future<Map<int, int>> ratings(int conversationId);
}
