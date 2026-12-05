import 'package:equatable/equatable.dart';
import 'package:ohara/core/network/api_endpoints.dart';
import 'package:ohara/core/network/base_remote_datasource.dart';
import 'package:ohara/core/shared/value_objects/money.dart';

/// A boutique's team price on one offer.
class TeamOffer extends Equatable {
  const TeamOffer({
    required this.offerId,
    required this.price,
    required this.teamPrice,
    required this.teamSize,
  });

  final String offerId;
  final Money price;
  final Money teamPrice;
  final int teamSize;

  int get savingPercent {
    final regular = price.approximateValue;
    if (regular <= 0) return 0;
    return (((regular - teamPrice.approximateValue) / regular) * 100).round();
  }

  @override
  List<Object?> get props => [offerId, teamPrice, teamSize];
}

class TeamMember extends Equatable {
  const TeamMember({required this.name, required this.isLeader, this.image});

  final String name;
  final String? image;
  final bool isLeader;

  @override
  List<Object?> get props => [name, isLeader];
}

enum TeamStatus {
  open,
  complete,
  expired;

  static TeamStatus fromWire(String? value) => switch (value) {
    'complete' => complete,
    'expired' => expired,
    _ => open,
  };
}

/// One team: who is in, how many seats are left, and until when.
class Team extends Equatable {
  const Team({
    required this.code,
    required this.status,
    required this.size,
    required this.seatsTaken,
    required this.expiresAt,
    required this.productId,
    required this.productTitle,
    required this.price,
    required this.members,
    required this.isMember,
    required this.used,
    this.teamPrice,
    this.productImage,
    this.unlockedUntil,
  });

  final String code;
  final TeamStatus status;
  final int size;
  final int seatsTaken;
  final DateTime expiresAt;
  final DateTime? unlockedUntil;
  final String productId;
  final String productTitle;
  final String? productImage;
  final Money price;
  final Money? teamPrice;
  final List<TeamMember> members;
  final bool isMember;

  /// She already bought at the team price.
  final bool used;

  int get seatsLeft => (size - seatsTaken).clamp(0, size);

  /// The price is hers to use at checkout now.
  bool get unlockedForMe =>
      isMember &&
      !used &&
      status == TeamStatus.complete &&
      (unlockedUntil?.isAfter(DateTime.now()) ?? false);

  @override
  List<Object?> get props => [code, status, seatsTaken, isMember, used];
}

class ProductTeams extends Equatable {
  const ProductTeams({
    this.offers = const [],
    this.open = const [],
    this.mine = const [],
  });

  final List<TeamOffer> offers;
  final List<Team> open;
  final List<Team> mine;

  @override
  List<Object?> get props => [offers, open, mine];
}

DateTime? _date(dynamic value) =>
    value is String ? DateTime.tryParse(value)?.toLocal() : null;

Team? teamFromJson(Map<String, dynamic> json) {
  final code = json['code'] as String?;
  final product = json['product'];
  if (code == null || product is! Map<String, dynamic>) return null;
  return Team(
    code: code,
    status: TeamStatus.fromWire(json['status'] as String?),
    size: (json['size'] as num?)?.toInt() ?? 2,
    seatsTaken: (json['seats_taken'] as num?)?.toInt() ?? 0,
    expiresAt: _date(json['expires_at']) ?? DateTime.now(),
    unlockedUntil: _date(json['unlocked_until']),
    productId: product['id'] as String? ?? '',
    productTitle: product['title'] as String? ?? '',
    productImage: product['image'] as String?,
    price: Money.fromJson(json['price']),
    teamPrice: Money.tryFromJson(json['team_price']),
    members: [
      for (final member in (json['members'] as List?) ?? const [])
        if (member is Map<String, dynamic>)
          TeamMember(
            name: member['name'] as String? ?? '',
            image: member['image'] as String?,
            isLeader: member['is_leader'] == true,
          ),
    ],
    isMember: json['is_member'] == true,
    used: json['used'] == true,
  );
}

ProductTeams productTeamsFromJson(Map<String, dynamic> json) => ProductTeams(
  offers: [
    for (final row in (json['offers'] as List?) ?? const [])
      if (row is Map<String, dynamic>)
        TeamOffer(
          offerId: row['offer_id'] as String? ?? '',
          price: Money.fromJson(row['price']),
          teamPrice: Money.fromJson(row['team_price']),
          teamSize: (row['team_size'] as num?)?.toInt() ?? 2,
        ),
  ],
  open: [
    for (final row in (json['teams'] as List?) ?? const [])
      if (row is Map<String, dynamic>) ?teamFromJson(row),
  ],
  mine: [
    for (final row in (json['mine'] as List?) ?? const [])
      if (row is Map<String, dynamic>) ?teamFromJson(row),
  ],
);

abstract interface class TeamBuysRemoteDataSource {
  Future<ProductTeams> forProduct(String productId);

  Future<Team> byCode(String code);

  Future<Team> start(String offerId);

  Future<Team> join(String code);

  /// The boutique's side. Null [teamPrice] turns it off.
  Future<void> setTerms(String offerId, {Money? teamPrice, int teamSize});
}

final class TeamBuysRemoteDataSourceImpl extends BaseRemoteDataSource
    implements TeamBuysRemoteDataSource {
  const TeamBuysRemoteDataSourceImpl(super.dio);

  Team _team(Map<String, dynamic> json) =>
      teamFromJson(json) ?? (throw const FormatException('Malformed team'));

  @override
  Future<ProductTeams> forProduct(String productId) async =>
      productTeamsFromJson(await getJson(ApiEndpoints.productTeams(productId)));

  @override
  Future<Team> byCode(String code) async =>
      _team(await getJson(ApiEndpoints.team(code)));

  @override
  Future<Team> start(String offerId) async =>
      _team(await postJson(ApiEndpoints.offerTeams(offerId)));

  @override
  Future<Team> join(String code) async =>
      _team(await postJson(ApiEndpoints.teamJoin(code)));

  @override
  Future<void> setTerms(
    String offerId, {
    Money? teamPrice,
    int teamSize = 2,
  }) async {
    await putJson(
      ApiEndpoints.sellerOfferTeam(offerId),
      body: {
        'team_price': teamPrice?.approximateValue.round(),
        if (teamPrice != null) 'team_size': teamSize,
      },
    );
  }
}
