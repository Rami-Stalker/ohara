import 'package:ohara/core/network/api_endpoints.dart';
import 'package:ohara/core/network/base_remote_datasource.dart';
import 'package:ohara/features/seller_quick_replies/domain/entities/quick_reply.dart';

/// `/seller/quick-replies` — scoped by the server to the shop on the token.
base class QuickRepliesRemoteDataSource extends BaseRemoteDataSource {
  const QuickRepliesRemoteDataSource(super.dio);

  Future<List<QuickReply>> list() async {
    final json = await getJson(ApiEndpoints.sellerQuickReplies);
    final rows = json['replies'];
    if (rows is! List) return const [];
    return [
      for (final row in rows.whereType<Map>())
        QuickReply.fromJson(row.cast<String, dynamic>()),
    ];
  }

  Future<QuickReply> create({required String title, required String body}) async =>
      QuickReply.fromJson(
        await postJson(
          ApiEndpoints.sellerQuickReplies,
          body: {'title': title, 'body': body},
        ),
      );

  Future<QuickReply> update(
    String id, {
    required String title,
    required String body,
  }) async => QuickReply.fromJson(
    await patchJson(
      ApiEndpoints.sellerQuickReply(id),
      body: {'title': title, 'body': body},
    ),
  );

  Future<void> remove(String id) =>
      deleteRequest(ApiEndpoints.sellerQuickReply(id));

  Future<void> markUsed(String id) =>
      postJson(ApiEndpoints.sellerQuickReplyUsed(id));
}
