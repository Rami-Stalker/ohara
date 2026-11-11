import 'package:ohara/core/shared/models/product_model.dart';

import 'package:ohara/features/discovery/data/models/product_page_model.dart';
import 'package:ohara/features/discovery/domain/entities/product_filters.dart';

abstract interface class DiscoveryRemoteDataSource {
  Future<ProductPageModel> getCollection(String key,
      {int page, int limit, String? sort});
  Future<ProductPageModel> getCategory(String category,
      {int page, int limit, ProductFilters filters});
  Future<ProductPageModel> getSeller(String sellerId, {int page, int limit});
  Future<ProductPageModel> getSimilar(String productId, {int page, int limit});
  Future<ProductPageModel> getRecommended({int page, int limit});
  Future<void> dismissRecommendation(String productId);
  Future<void> restoreRecommendation(String productId);
  Future<Map<String, List<ProductModel>>> getHome();
}
