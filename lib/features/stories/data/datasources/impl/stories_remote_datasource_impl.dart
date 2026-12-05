import 'package:ohara/core/network/api_endpoints.dart';
import 'package:ohara/core/network/base_remote_datasource.dart';
import 'package:ohara/core/shared/entities/story_sticker.dart';
import 'package:ohara/core/shared/models/story_model.dart';
import 'package:ohara/features/stories/data/datasources/stories_remote_datasource.dart';
import 'package:ohara/features/stories/data/models/sticker_results_model.dart';
import 'package:ohara/features/stories/data/models/story_analytics_model.dart';
import 'package:ohara/features/stories/data/models/story_viewer_model.dart';
import 'package:ohara/features/stories/domain/entities/sticker_results.dart';

final class StoriesRemoteDataSourceImpl extends BaseRemoteDataSource
    implements StoriesRemoteDataSource {
  const StoriesRemoteDataSourceImpl(super.dio);

  @override
  Future<List<StoryModel>> getActiveStories() async {
    final list = await getList(ApiEndpoints.stories);
    return list
        .map((e) => StoryModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> recordView(String storyId) async {
    await postJson(ApiEndpoints.storyView(storyId));
  }

  @override
  Future<void> react(String storyId, String emoji) async {
    await postJson(ApiEndpoints.storyReact(storyId), body: {'emoji': emoji});
  }

  @override
  Future<void> removeReaction(String storyId) =>
      deleteRequest(ApiEndpoints.storyReact(storyId));

  @override
  Future<StoryAnalyticsModel> getAnalytics(String storyId) async {
    final json = await getJson(ApiEndpoints.sellerStoryAnalytics(storyId));
    return StoryAnalyticsModel.fromJson(json);
  }

  @override
  Future<List<StoryViewerModel>> getViewers(String storyId) async {
    final list = await getList(ApiEndpoints.sellerStoryViewers(storyId));
    return list
        .map((e) => StoryViewerModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<StorySticker> respondToSticker(
    String storyId,
    String stickerId,
    Map<String, dynamic> body,
  ) async {
    final json = await postJson(
      ApiEndpoints.storySticker(storyId, stickerId),
      body: body,
    );
    final sticker = StorySticker.fromJson(json);
    if (sticker == null) throw const FormatException('Unknown sticker');
    return sticker;
  }

  @override
  Future<List<StickerResults>> stickerResults(String storyId) async {
    final list = await getList(ApiEndpoints.sellerStoryStickers(storyId));
    return [
      for (final item in list)
        if (item is Map<String, dynamic>) ?stickerResultsFromJson(item),
    ];
  }
}
