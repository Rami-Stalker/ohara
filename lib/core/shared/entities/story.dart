// shared/entities/story.dart

import 'package:equatable/equatable.dart';
import 'package:ohara/core/shared/entities/media.dart';
import 'package:ohara/core/shared/entities/product.dart';
import 'package:ohara/core/shared/entities/story_sticker.dart';
import 'package:ohara/core/shared/entities/user.dart';

class Story extends Equatable {
  final String id;
  final User user;

  /// One or more media frames that make up the story.
  final List<MediaItem> media;

  final String? link;

  /// The piece the story is about, when it tags one — «تسوّقي القطعة».
  final String? productId;

  /// Every piece the story tags, first one first. Empty from a server that
  /// sends only [productId].
  final List<Product> products;
  final bool isViewed;

  /// The current viewer's reaction emoji, if any.
  final String? myReaction;

  final DateTime expiresAt;
  final DateTime createdAt;

  /// «المقرّبات» — shared only with the author's close friends. The green
  /// ring and the badge in the viewer.
  final bool isCloseFriends;

  /// Polls, questions and countdowns placed on the frame.
  final List<StorySticker> stickers;

  const Story({
    required this.id,
    required this.user,
    this.media = const [],
    this.link,
    this.productId,
    this.products = const [],
    this.isViewed = false,
    this.myReaction,
    required this.expiresAt,
    required this.createdAt,
    this.isCloseFriends = false,
    this.stickers = const [],
  });

  /// First frame — the story's cover.
  MediaItem? get cover => media.isNotEmpty ? media.first : null;
  String? get coverUrl => cover?.displayUrl;

  bool get isActive => expiresAt.isAfter(DateTime.now());
  bool get hasReacted => myReaction != null;

  @override
  List<Object?> get props => [
        id,
        user,
        media,
        link,
        productId,
        products,
        isViewed,
        myReaction,
        expiresAt,
        createdAt,
        isCloseFriends,
        stickers,
      ];
}
