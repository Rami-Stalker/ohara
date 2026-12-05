import 'package:equatable/equatable.dart';
import 'package:ohara/core/network/api_endpoints.dart';
import 'package:ohara/core/network/base_remote_datasource.dart';
import 'package:ohara/core/shared/value_objects/money.dart';

enum LiveStatus {
  scheduled,
  live,
  ended,
  cancelled;

  static LiveStatus fromWire(String? value) => switch (value) {
    'live' => live,
    'ended' => ended,
    'cancelled' => cancelled,
    _ => scheduled,
  };
}

/// A piece shown in a stream. Tapping it opens the product page.
class LiveProduct extends Equatable {
  const LiveProduct({
    required this.offerId,
    required this.productId,
    required this.title,
    required this.price,
    required this.pinned,
    required this.inStock,
    this.image,
  });

  final String offerId;
  final String productId;
  final String title;
  final String? image;
  final Money price;
  final bool pinned;
  final bool inStock;

  @override
  List<Object?> get props => [offerId, pinned, inStock, price];
}

/// The code that only works while she is on air.
class LiveOffer extends Equatable {
  const LiveOffer({
    required this.code,
    required this.discountPercent,
    required this.active,
  });

  final String code;
  final int discountPercent;
  final bool active;

  @override
  List<Object?> get props => [code, discountPercent, active];
}

class LiveStream extends Equatable {
  const LiveStream({
    required this.id,
    required this.title,
    required this.status,
    required this.sellerId,
    required this.sellerName,
    required this.isMine,
    required this.reminded,
    required this.remindersCount,
    required this.videoAvailable,
    required this.products,
    this.sellerImage,
    this.coverUrl,
    this.scheduledAt,
    this.startedAt,
    this.liveOffer,
  });

  final String id;
  final String title;
  final String? coverUrl;
  final LiveStatus status;
  final DateTime? scheduledAt;
  final DateTime? startedAt;
  final String sellerId;
  final String sellerName;
  final String? sellerImage;
  final bool isMine;
  final bool reminded;
  final int remindersCount;

  /// False until the platform has a video provider configured.
  final bool videoAvailable;
  final LiveOffer? liveOffer;
  final List<LiveProduct> products;

  bool get isLive => status == LiveStatus.live;
  bool get isOver =>
      status == LiveStatus.ended || status == LiveStatus.cancelled;
  LiveProduct? get pinned => products.where((p) => p.pinned).firstOrNull;

  /// The picture on its card: her cover, else the first piece.
  String? get cardImage =>
      coverUrl ?? products.map((p) => p.image).nonNulls.firstOrNull;

  static LiveStream? fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String?;
    if (id == null) return null;
    final seller = json['seller'] is Map<String, dynamic>
        ? json['seller'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final offer = json['live_offer'];
    return LiveStream(
      id: id,
      title: json['title'] as String? ?? '',
      coverUrl: json['cover_url'] as String?,
      status: LiveStatus.fromWire(json['status'] as String?),
      scheduledAt: _date(json['scheduled_at']),
      startedAt: _date(json['started_at']),
      sellerId: seller['id'] as String? ?? '',
      sellerName: seller['name'] as String? ?? '',
      sellerImage: seller['image_url'] as String?,
      isMine: json['is_mine'] == true,
      reminded: json['reminded'] == true,
      remindersCount: (json['reminders_count'] as num?)?.toInt() ?? 0,
      videoAvailable: json['video_available'] == true,
      liveOffer: offer is Map<String, dynamic> && offer['code'] is String
          ? LiveOffer(
              code: offer['code'] as String,
              discountPercent:
                  (offer['discount_percent'] as num?)?.round() ?? 0,
              active: offer['active'] == true,
            )
          : null,
      products: [
        for (final row in (json['products'] as List?) ?? const [])
          if (row is Map<String, dynamic>) ?_product(row),
      ],
    );
  }

  static LiveProduct? _product(Map<String, dynamic> row) {
    final product = row['product'];
    final offerId = row['offer_id'] as String?;
    if (offerId == null || product is! Map<String, dynamic>) return null;
    return LiveProduct(
      offerId: offerId,
      productId: product['id'] as String? ?? '',
      title: product['title'] as String? ?? '',
      image: product['image'] as String?,
      price: Money.fromJson(row['price']),
      pinned: row['pinned'] == true,
      inStock: row['in_stock'] != false,
    );
  }

  @override
  List<Object?> get props => [
    id,
    status,
    reminded,
    remindersCount,
    liveOffer,
    products,
    videoAvailable,
  ];
}

class LiveComment extends Equatable {
  const LiveComment({
    required this.id,
    required this.text,
    required this.userName,
    required this.createdAt,
    this.userImage,
  });

  final String id;
  final String text;
  final String userName;
  final String? userImage;
  final DateTime createdAt;

  static LiveComment? fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String?;
    final at = _date(json['created_at']);
    if (id == null || at == null) return null;
    final user = json['user'] is Map<String, dynamic>
        ? json['user'] as Map<String, dynamic>
        : const <String, dynamic>{};
    return LiveComment(
      id: id,
      text: json['text'] as String? ?? '',
      userName: user['name'] as String? ?? '',
      userImage: user['image_url'] as String?,
      createdAt: at,
    );
  }

  @override
  List<Object?> get props => [id];
}

/// What the video provider needs to put her in the room.
class LiveJoin extends Equatable {
  const LiveJoin({
    required this.provider,
    required this.url,
    required this.token,
    required this.canPublish,
  });

  final String provider;
  final String url;
  final String token;
  final bool canPublish;

  static LiveJoin fromJson(Map<String, dynamic> json) => LiveJoin(
    provider: json['provider'] as String? ?? 'none',
    url: json['url'] as String? ?? '',
    token: json['token'] as String? ?? '',
    canPublish: json['canPublish'] == true,
  );

  @override
  List<Object?> get props => [provider, url, token, canPublish];
}

DateTime? _date(dynamic value) =>
    value is String ? DateTime.tryParse(value)?.toLocal() : null;

abstract interface class LiveRemoteDataSource {
  Future<List<LiveStream>> feed();

  Future<List<LiveStream>> mine();

  Future<LiveStream> detail(String id);

  Future<LiveStream> create({
    required String title,
    required List<String> offerIds,
    DateTime? scheduledAt,
    int? liveDiscountPercent,
  });

  Future<LiveJoin> start(String id);

  Future<LiveStream> end(String id);

  Future<LiveStream> pin(String id, String offerId);

  Future<LiveJoin> watch(String id);

  Future<List<LiveComment>> comments(String id, {DateTime? after});

  Future<LiveComment?> comment(String id, String text);

  Future<void> hideComment(String id, String commentId);

  Future<bool> toggleReminder(String id);
}

final class LiveRemoteDataSourceImpl extends BaseRemoteDataSource
    implements LiveRemoteDataSource {
  const LiveRemoteDataSourceImpl(super.dio);

  LiveStream _stream(Map<String, dynamic> json) =>
      LiveStream.fromJson(json) ??
      (throw const FormatException('Malformed stream'));

  @override
  Future<List<LiveStream>> feed() async => [
    for (final row in await getList(ApiEndpoints.live))
      if (row is Map<String, dynamic>) ?LiveStream.fromJson(row),
  ];

  @override
  Future<List<LiveStream>> mine() async => [
    for (final row in await getList(ApiEndpoints.liveMine))
      if (row is Map<String, dynamic>) ?LiveStream.fromJson(row),
  ];

  @override
  Future<LiveStream> detail(String id) async =>
      _stream(await getJson(ApiEndpoints.liveStream(id)));

  @override
  Future<LiveStream> create({
    required String title,
    required List<String> offerIds,
    DateTime? scheduledAt,
    int? liveDiscountPercent,
  }) async => _stream(
    await postJson(
      ApiEndpoints.live,
      body: {
        'title': title,
        'offer_ids': offerIds,
        'scheduled_at': ?scheduledAt?.toUtc().toIso8601String(),
        'live_discount_percent': ?liveDiscountPercent,
      },
    ),
  );

  @override
  Future<LiveJoin> start(String id) async =>
      LiveJoin.fromJson(await postJson(ApiEndpoints.liveStart(id)));

  @override
  Future<LiveStream> end(String id) async =>
      _stream(await postJson(ApiEndpoints.liveEnd(id)));

  @override
  Future<LiveStream> pin(String id, String offerId) async => _stream(
    await postJson(ApiEndpoints.livePin(id), body: {'offer_id': offerId}),
  );

  @override
  Future<LiveJoin> watch(String id) async =>
      LiveJoin.fromJson(await postJson(ApiEndpoints.liveWatch(id)));

  @override
  Future<List<LiveComment>> comments(String id, {DateTime? after}) async => [
    for (final row in await getList(
      ApiEndpoints.liveComments(id),
      query: {'after': ?after?.toUtc().toIso8601String()},
    ))
      if (row is Map<String, dynamic>) ?LiveComment.fromJson(row),
  ];

  @override
  Future<LiveComment?> comment(String id, String text) async =>
      LiveComment.fromJson(
        await postJson(ApiEndpoints.liveComments(id), body: {'text': text}),
      );

  @override
  Future<void> hideComment(String id, String commentId) =>
      deleteRequest(ApiEndpoints.liveComment(id, commentId));

  @override
  Future<bool> toggleReminder(String id) async =>
      (await postJson(ApiEndpoints.liveRemind(id)))['reminded'] == true;
}
