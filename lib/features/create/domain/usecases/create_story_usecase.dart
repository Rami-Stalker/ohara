import 'package:ohara/core/result/result.dart';
import 'package:ohara/core/shared/entities/media.dart';
import 'package:ohara/core/shared/entities/story.dart';
import 'package:ohara/core/shared/entities/story_sticker.dart';

import 'package:ohara/features/create/domain/repositories/create_repository.dart';

class CreateStoryUseCase {
  const CreateStoryUseCase(this._repository);
  final CreateRepository _repository;

  Future<Result<Story>> call({
    required String mediaUrl,
    MediaType type = MediaType.image,
    String? link,
    bool closeFriendsOnly = false,
    List<StoryStickerDraft> stickers = const [],
  }) =>
      _repository.createStory(
        mediaUrl: mediaUrl,
        type: type,
        link: link,
        closeFriendsOnly: closeFriendsOnly,
        stickers: stickers,
      );
}
