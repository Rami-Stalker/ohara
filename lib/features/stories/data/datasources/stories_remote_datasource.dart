import 'package:ohara/core/shared/entities/story_sticker.dart';
import 'package:ohara/core/shared/models/story_model.dart';
import 'package:ohara/features/stories/data/models/story_analytics_model.dart';
import 'package:ohara/features/stories/data/models/story_viewer_model.dart';
import 'package:ohara/features/stories/domain/entities/sticker_results.dart';

abstract interface class StoriesRemoteDataSource {
  Future<List<StoryModel>> getActiveStories();

  Future<void> recordView(String storyId);

  Future<void> react(String storyId, String emoji);

  Future<void> removeReaction(String storyId);

  Future<StoryAnalyticsModel> getAnalytics(String storyId);

  Future<List<StoryViewerModel>> getViewers(String storyId);

  /// Votes, asks, or sets a countdown reminder; returns the sticker as she
  /// now sees it (a poll's tally appears once she has voted).
  Future<StorySticker> respondToSticker(
    String storyId,
    String stickerId,
    Map<String, dynamic> body,
  );

  /// The author's view of every sticker on her story.
  Future<List<StickerResults>> stickerResults(String storyId);
}
