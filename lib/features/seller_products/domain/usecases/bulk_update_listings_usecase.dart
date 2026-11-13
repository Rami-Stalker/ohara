import 'package:ohara/core/result/result.dart';

import 'package:ohara/features/seller_products/domain/entities/bulk_update.dart';
import 'package:ohara/features/seller_products/domain/repositories/seller_products_repository.dart';

class BulkUpdateListingsUseCase {
  const BulkUpdateListingsUseCase(this._repository);
  final SellerProductsRepository _repository;

  Future<Result<BulkOutcome>> call(List<String> offerIds, BulkChange change) =>
      _repository.bulkUpdate(offerIds, change);
}
