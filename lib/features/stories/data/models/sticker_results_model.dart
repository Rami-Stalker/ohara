import 'package:ohara/core/shared/models/user_model.dart';
import 'package:ohara/features/stories/domain/entities/sticker_results.dart';

/// Wire → domain for `GET /seller/stories/:id/stickers`.
StickerResults? stickerResultsFromJson(Map<String, dynamic> json) {
  final id = json['id'] as String?;
  final kind = json['kind'] as String?;
  if (id == null || kind == null) return null;
  List<Map<String, dynamic>> rows(String key) => [
    for (final row in (json[key] as List?) ?? const [])
      if (row is Map<String, dynamic> && row['user'] is Map<String, dynamic>)
        row,
  ];
  return StickerResults(
    id: id,
    kind: kind,
    title:
        (json['question'] ?? json['prompt'] ?? json['title']) as String? ?? '',
    options: [
      for (final option in (json['options'] as List?) ?? const [])
        if (option is String) option,
    ],
    percentages: [
      for (final value in (json['results'] as List?) ?? const [])
        (value as num).toInt(),
    ],
    totalVotes: (json['total_votes'] as num?)?.toInt() ?? 0,
    voters: [
      for (final row in rows('voters'))
        StickerVoter(
          user: UserModel.fromJson(row['user'] as Map<String, dynamic>),
          optionIndex: (row['option_index'] as num?)?.toInt() ?? 0,
        ),
    ],
    answers: [
      for (final row in rows('answers'))
        StickerAnswer(
          user: UserModel.fromJson(row['user'] as Map<String, dynamic>),
          text: row['text'] as String? ?? '',
          createdAt:
              DateTime.tryParse(row['created_at'] as String? ?? '')?.toLocal() ??
              DateTime.now(),
        ),
    ],
    remindersCount: (json['reminders_count'] as num?)?.toInt() ?? 0,
  );
}
