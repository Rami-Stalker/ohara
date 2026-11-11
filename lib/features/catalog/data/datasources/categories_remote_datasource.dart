import 'package:ohara/features/catalog/domain/entities/category_attributes.dart';
import 'package:ohara/features/catalog/domain/entities/category_node.dart';
import 'package:ohara/features/catalog/domain/entities/size_chart.dart';

abstract interface class CategoriesRemoteDataSource {
  /// The whole tree, nested, roots first.
  Future<List<CategoryNode>> tree();

  /// The extra fields one category governs, with inheritance already resolved
  /// by the server.
  Future<CategoryAttributeSchema> attributeSchema(String categoryId);

  /// The size chart a category measures by, inherited from its department.
  /// Null when it has none.
  Future<SizeChart?> sizeChart(String categoryId, {required bool arabic});
}
