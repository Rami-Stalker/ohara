import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/features/catalog/domain/entities/category_node.dart';
import 'package:ohara/features/catalog/presentation/providers/categories_provider.dart';
import 'package:ohara/features/discovery/domain/entities/product_filters.dart';
import 'package:ohara/features/discovery/presentation/providers/discovery_providers.dart';
import 'package:ohara/features/discovery/presentation/providers/sponsored_providers.dart';
import 'package:ohara/features/discovery/presentation/screens/collection_screen.dart';
import 'package:ohara/features/discovery/presentation/widgets/product_filter_bar.dart';

/// A category page is just a discovery collection scoped to one category —
/// real, paginated, infinite-scrolling products from the backend.
class CategoryScreen extends ConsumerWidget {
  const CategoryScreen({super.key, required this.category});

  /// The department's slug, as it travels in the route.
  final String category;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final slug = category.toLowerCase();
    final filters = ref.watch(categoryFiltersProvider(slug));
    void setFilters(ProductFilters next) =>
        ref.read(categoryFiltersProvider(slug).notifier).state = next;

    return CollectionScreen(
      provider: categoryProductsProvider(slug),
      title: _title(context, ref, slug),
      sponsoredKey: categorySponsoredKey(slug),
      filterBar: ProductFilterBar(filters: filters, onChanged: setFilters),
      onClearFilters: filters.narrows
          ? () => setFilters(ProductFilters.none)
          : null,
    );
  }

  /// The department's own name, looked up in the catalogue tree.
  ///
  /// The title used to be the slug with its first letter capitalised, which
  /// put "Baby-clothing" at the head of an otherwise Arabic page. The tree is
  /// already cached for the product form, so this costs nothing; while it
  /// loads, or for a slug it does not know, the generic heading stands in.
  String _title(BuildContext context, WidgetRef ref, String slug) {
    final match = _find(switch (ref.watch(categoryTreeProvider)) {
      AsyncData(:final value) => value,
      _ => const <CategoryNode>[],
    }, slug);
    return match?.name ?? context.l10n.categoryTitle;
  }

  static CategoryNode? _find(List<CategoryNode> nodes, String slug) {
    for (final node in nodes) {
      if (node.category.slug.toLowerCase() == slug) return node;
      final inChildren = _find(node.children, slug);
      if (inChildren != null) return inChildren;
    }
    return null;
  }
}
