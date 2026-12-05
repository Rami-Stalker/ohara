import 'package:equatable/equatable.dart';
import 'package:ohara/core/network/api_endpoints.dart';
import 'package:ohara/core/network/base_remote_datasource.dart';
import 'package:ohara/core/shared/entities/product.dart';
import 'package:ohara/core/shared/models/product_model.dart';

/// «ملخص المراجعات» — the reviews in a few sentences, with the figures.
class ReviewSummary extends Equatable {
  const ReviewSummary({
    required this.summary,
    required this.byModel,
    required this.reviewsCount,
    required this.average,
    this.praised = const [],
    this.criticised = const [],
    this.fitSmall,
    this.fitTrue,
    this.fitLarge,
  });

  final String summary;

  /// Written by a model rather than by the rules — said so on the card.
  final bool byModel;
  final int reviewsCount;
  final double average;
  final List<String> praised;
  final List<String> criticised;
  final int? fitSmall;
  final int? fitTrue;
  final int? fitLarge;

  bool get hasFit => fitSmall != null;

  @override
  List<Object?> get props => [summary, reviewsCount];
}

ReviewSummary? reviewSummaryFromJson(Map<String, dynamic> json) {
  final body = json['summary'];
  if (body is! Map<String, dynamic>) return null;
  final fit = body['fit'];
  List<String> labels(String key) => [
    for (final row in (body[key] as List?) ?? const [])
      if (row is Map<String, dynamic> && row['label'] is String)
        row['label'] as String,
  ];
  return ReviewSummary(
    summary: body['summary'] as String? ?? '',
    byModel: body['generated_by'] == 'ai',
    reviewsCount: (body['reviews_count'] as num?)?.toInt() ?? 0,
    average: (body['average'] as num?)?.toDouble() ?? 0,
    praised: labels('praised'),
    criticised: labels('criticised'),
    fitSmall: fit is Map ? (fit['small'] as num?)?.toInt() : null,
    fitTrue: fit is Map ? (fit['true_to_size'] as num?)?.toInt() : null,
    fitLarge: fit is Map ? (fit['large'] as num?)?.toInt() : null,
  );
}

abstract interface class SmartShoppingRemoteDataSource {
  Future<ReviewSummary?> reviewSummary(String productId);

  Future<List<Product>> completeTheLook(String productId);
}

final class SmartShoppingRemoteDataSourceImpl extends BaseRemoteDataSource
    implements SmartShoppingRemoteDataSource {
  const SmartShoppingRemoteDataSourceImpl(super.dio);

  @override
  Future<ReviewSummary?> reviewSummary(String productId) async =>
      reviewSummaryFromJson(
        await getJson(ApiEndpoints.productReviewSummary(productId)),
      );

  @override
  Future<List<Product>> completeTheLook(String productId) async {
    final json = await getJson(ApiEndpoints.productCompleteTheLook(productId));
    return [
      for (final row in (json['products'] as List?) ?? const [])
        if (row is Map<String, dynamic>) ProductModel.fromJson(row),
    ];
  }
}
