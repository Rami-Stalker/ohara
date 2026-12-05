import 'package:equatable/equatable.dart';

/// An interactive sticker on a story — «تصويت», «اسأليني», «عدّ تنازلي».
///
/// The definition and the viewer's state arrive together from the server; the
/// client never tallies a poll itself, so the percentages she sees are the
/// ones everybody else sees.
sealed class StorySticker extends Equatable {
  const StorySticker({required this.id, required this.x, required this.y});

  final String id;

  /// 0–1 across the frame from the leading edge, and 0–1 down it.
  final double x;
  final double y;

  static StorySticker? fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String?;
    if (id == null) return null;
    final x = (json['x'] as num?)?.toDouble() ?? 0.5;
    final y = (json['y'] as num?)?.toDouble() ?? 0.6;
    switch (json['kind']) {
      case 'poll':
        final options = [
          for (final option in (json['options'] as List?) ?? const [])
            if (option is String) option,
        ];
        if (options.length < 2) return null;
        final results = json['results'] as List?;
        return PollSticker(
          id: id,
          x: x,
          y: y,
          question: json['question'] as String? ?? '',
          options: options,
          myVote: (json['my_vote'] as num?)?.toInt(),
          totalVotes: (json['total_votes'] as num?)?.toInt(),
          results: results == null
              ? null
              : [for (final value in results) (value as num).toInt()],
        );
      case 'question':
        return QuestionSticker(
          id: id,
          x: x,
          y: y,
          prompt: json['prompt'] as String? ?? '',
          answered: json['answered'] == true,
          answersCount: (json['answers_count'] as num?)?.toInt(),
        );
      case 'countdown':
        final endsAt = DateTime.tryParse(json['ends_at'] as String? ?? '');
        if (endsAt == null) return null;
        return CountdownSticker(
          id: id,
          x: x,
          y: y,
          title: json['title'] as String? ?? '',
          endsAt: endsAt.toLocal(),
          reminded: json['reminded'] == true,
          remindersCount: (json['reminders_count'] as num?)?.toInt(),
        );
    }
    return null;
  }

  static List<StorySticker> listFromJson(dynamic raw) => [
    for (final item in (raw as List?) ?? const [])
      if (item is Map<String, dynamic>) ?StorySticker.fromJson(item),
  ];
}

class PollSticker extends StorySticker {
  const PollSticker({
    required super.id,
    required super.x,
    required super.y,
    required this.question,
    required this.options,
    this.myVote,
    this.totalVotes,
    this.results,
  });

  final String question;
  final List<String> options;

  /// Her choice, or null before she has voted.
  final int? myVote;

  /// Null until she votes — the tally is hidden before, as in every poll.
  final int? totalVotes;

  /// Whole percentages per option, summing to 100. Null until revealed.
  final List<int>? results;

  bool get revealed => results != null;

  @override
  List<Object?> get props => [id, question, options, myVote, results];
}

class QuestionSticker extends StorySticker {
  const QuestionSticker({
    required super.id,
    required super.x,
    required super.y,
    required this.prompt,
    this.answered = false,
    this.answersCount,
  });

  final String prompt;
  final bool answered;

  /// For the author only.
  final int? answersCount;

  @override
  List<Object?> get props => [id, prompt, answered, answersCount];
}

class CountdownSticker extends StorySticker {
  const CountdownSticker({
    required super.id,
    required super.x,
    required super.y,
    required this.title,
    required this.endsAt,
    this.reminded = false,
    this.remindersCount,
  });

  final String title;
  final DateTime endsAt;

  /// Whether she asked to be told when it ends.
  final bool reminded;

  /// For the author only.
  final int? remindersCount;

  bool isOver(DateTime now) => !endsAt.isAfter(now);

  @override
  List<Object?> get props => [id, title, endsAt, reminded, remindersCount];
}

/// A sticker as the author builds it, before the server gives it an id.
sealed class StoryStickerDraft {
  const StoryStickerDraft({this.x = 0.5, this.y = 0.6});

  final double x;
  final double y;

  Map<String, dynamic> toJson();
}

class PollStickerDraft extends StoryStickerDraft {
  const PollStickerDraft({
    required this.question,
    required this.options,
    super.x,
    super.y,
  });

  final String question;
  final List<String> options;

  @override
  Map<String, dynamic> toJson() => {
    'kind': 'poll',
    'question': question.trim(),
    'options': [for (final option in options) option.trim()],
    'x': x,
    'y': y,
  };
}

class QuestionStickerDraft extends StoryStickerDraft {
  const QuestionStickerDraft({required this.prompt, super.x, super.y});

  final String prompt;

  @override
  Map<String, dynamic> toJson() => {
    'kind': 'question',
    'prompt': prompt.trim(),
    'x': x,
    'y': y,
  };
}

class CountdownStickerDraft extends StoryStickerDraft {
  const CountdownStickerDraft({
    required this.title,
    required this.endsAt,
    super.x,
    super.y,
  });

  final String title;
  final DateTime endsAt;

  @override
  Map<String, dynamic> toJson() => {
    'kind': 'countdown',
    'title': title.trim(),
    'ends_at': endsAt.toUtc().toIso8601String(),
    'x': x,
    'y': y,
  };
}
