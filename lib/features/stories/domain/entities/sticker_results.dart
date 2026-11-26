import 'package:equatable/equatable.dart';
import 'package:ohara/core/shared/entities/user.dart';

/// What the author sees of one sticker on her story: who voted for what,
/// every question she was asked, and how many asked to be reminded.
class StickerResults extends Equatable {
  const StickerResults({
    required this.id,
    required this.kind,
    required this.title,
    this.options = const [],
    this.percentages = const [],
    this.totalVotes = 0,
    this.voters = const [],
    this.answers = const [],
    this.remindersCount = 0,
  });

  final String id;

  /// `poll`, `question` or `countdown`.
  final String kind;

  /// The poll's question, the question box's prompt or the countdown's title.
  final String title;
  final List<String> options;
  final List<int> percentages;
  final int totalVotes;
  final List<StickerVoter> voters;
  final List<StickerAnswer> answers;
  final int remindersCount;

  @override
  List<Object?> get props => [id, totalVotes, answers.length, remindersCount];
}

class StickerVoter extends Equatable {
  const StickerVoter({required this.user, required this.optionIndex});

  final User user;
  final int optionIndex;

  @override
  List<Object?> get props => [user.id, optionIndex];
}

class StickerAnswer extends Equatable {
  const StickerAnswer({
    required this.user,
    required this.text,
    required this.createdAt,
  });

  final User user;
  final String text;
  final DateTime createdAt;

  @override
  List<Object?> get props => [user.id, text, createdAt];
}
