import 'package:equatable/equatable.dart';
import 'package:ohara/core/network/api_endpoints.dart';
import 'package:ohara/core/network/base_remote_datasource.dart';
import 'package:ohara/core/shared/entities/user.dart';
import 'package:ohara/core/shared/models/user_model.dart';

/// One person on — or offered for — her close-friends list.
class CloseFriendEntry extends Equatable {
  const CloseFriendEntry({
    required this.user,
    required this.isCloseFriend,
    this.mutual = false,
  });

  final User user;
  final bool isCloseFriend;

  /// She follows them and they follow her back.
  final bool mutual;

  CloseFriendEntry copyWith({bool? isCloseFriend}) => CloseFriendEntry(
    user: user,
    isCloseFriend: isCloseFriend ?? this.isCloseFriend,
    mutual: mutual,
  );

  @override
  List<Object?> get props => [user.id, isCloseFriend, mutual];
}

/// `/close-friends` — her list; nobody else can read it.
abstract interface class CloseFriendsRemoteDataSource {
  Future<List<CloseFriendEntry>> list();

  Future<List<CloseFriendEntry>> suggestions({String? query});

  Future<void> add(String userId);

  Future<void> remove(String userId);
}

final class CloseFriendsRemoteDataSourceImpl extends BaseRemoteDataSource
    implements CloseFriendsRemoteDataSource {
  const CloseFriendsRemoteDataSourceImpl(super.dio);

  static CloseFriendEntry? _entry(dynamic raw, {required bool onList}) {
    if (raw is! Map<String, dynamic>) return null;
    final user = raw['user'];
    if (user is! Map<String, dynamic>) return null;
    return CloseFriendEntry(
      user: UserModel.fromJson(user),
      isCloseFriend: raw['is_close_friend'] as bool? ?? onList,
      mutual: raw['mutual'] == true,
    );
  }

  @override
  Future<List<CloseFriendEntry>> list() async => [
    for (final row in await getList(ApiEndpoints.closeFriends))
      ?_entry(row, onList: true),
  ];

  @override
  Future<List<CloseFriendEntry>> suggestions({String? query}) async => [
    for (final row in await getList(
      ApiEndpoints.closeFriendSuggestions,
      query: {if (query != null && query.trim().isNotEmpty) 'q': query.trim()},
    ))
      ?_entry(row, onList: false),
  ];

  @override
  Future<void> add(String userId) async {
    await putJson(ApiEndpoints.closeFriend(userId));
  }

  @override
  Future<void> remove(String userId) =>
      deleteRequest(ApiEndpoints.closeFriend(userId));
}
