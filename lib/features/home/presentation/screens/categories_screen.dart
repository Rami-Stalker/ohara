import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/errors/failure_exception.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/features/catalog/domain/entities/category_node.dart';
import 'package:ohara/features/catalog/presentation/providers/categories_provider.dart';

/// The shop's departments, from the catalogue's own tree.
///
/// This page used to hold a hand-written list of eight departments, on the
/// stated grounds that "the client has no categories endpoint yet". It does —
/// `GET /categories` is public and `categoryTreeProvider` has been reading it
/// for the search screen all along. So the grid named departments the shop
/// might not stock, in a fixed order, and could never show a ninth.
///
/// Worse than the list was where a tile went: it pushed the department's
/// *display name* into free-text search, while `home_categories_showcase` and
/// the search screen both push `categoryOf(slug)`. The same tap meant two
/// different things depending on where she made it, and one of them was a
/// keyword guess against a translated label.
///
/// The palette stays local. A colour per department is presentation, and the
/// catalogue has no opinion about it; it is assigned by position so the grid
/// looks deliberate however many departments come back.
class CategoriesScreen extends ConsumerWidget {
  const CategoriesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tree = ref.watch(categoryTreeProvider);

    return OharaScrollPage(
      slivers: [
        PremiumAppBar(title: context.l10n.categories, showBack: true),
        switch (tree) {
          AsyncData(:final value) => _grid(_departmentsOf(value)),
          AsyncError(:final error) => SliverFillRemaining(
            hasScrollBody: false,
            child: DsErrorState(
              message: messageOf(error),
              onRetry: () => ref.invalidate(categoryTreeProvider),
            ),
          ),
          _ => const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(child: DsLoadingIndicator()),
          ),
        },
        DsGaps.sliverBottomSafe,
      ],
    );
  }

  /// Level one, or the roots themselves where a root has no children — the
  /// same reading the search screen's chips take, so the two never disagree
  /// about what a department is.
  List<CategoryNode> _departmentsOf(List<CategoryNode> roots) => [
    for (final root in roots) ...root.children.isEmpty ? [root] : root.children,
  ];

  Widget _grid(List<CategoryNode> departments) {
    if (departments.isEmpty) {
      return const SliverFillRemaining(
        hasScrollBody: false,
        child: _EmptyDepartments(),
      );
    }

    return SliverPadding(
      padding: const EdgeInsets.all(DsSpacing.lg),
      sliver: SliverGrid.builder(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: DsSpacing.md,
          crossAxisSpacing: DsSpacing.md,
          childAspectRatio: 0.95,
        ),
        itemCount: departments.length,
        itemBuilder: (context, index) =>
            _DepartmentCard(department: departments[index], index: index),
      ),
    );
  }
}

/// One department as a soft-frame card dressed for what it holds.
///
/// The look comes from the department itself ([DsCategoryMotif]): blossom for
/// evening wear, silk for abayas, light for beauty, champagne for perfume and
/// jewellery. Departments the motif does not recognise take the next look of
/// a curated cycle, so two neighbours never match.
class _DepartmentCard extends StatelessWidget {
  const _DepartmentCard({required this.department, required this.index});

  final CategoryNode department;
  final int index;

  @override
  Widget build(BuildContext context) {
    final text = context.dsText;
    final motif = DsCategoryMotif.of(
      '${department.category.slug} ${department.name}',
      index: index,
    );
    final recipe = DsCardRecipe.of(context, motif.style);
    // What sits under a department: its own children, or the pieces in it.
    final subtitle = department.children.isEmpty
        ? department.crumb
        : department.children.map((child) => child.name).take(3).join(' · ');

    return DsStaggerAnimations.item(
      index: index,
      child: DsSoftFrame(
        style: motif.style,
        ornaments: motif.ornaments,
        padding: const EdgeInsets.all(DsSpacing.sm),
        // The slug, like everywhere else that opens a category. The display
        // name went to free-text search and matched whatever it happened to.
        onTap: () =>
            context.push(RoutePaths.categoryOf(department.category.slug)),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            DsIconHalo(
              icon: motif.icon,
              style: motif.style,
              size: DsSizes.avatarLg,
              accent: DsHaloAccent.values[1 + index % 3],
            ),
            DsGaps.vSm,
            Text(
              department.name,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.tileTitle.bold.tint(recipe.ink),
            ),
            DsGaps.vXxs,
            Text(
              subtitle,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: text.caption.tint(recipe.inkSoft),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyDepartments extends StatelessWidget {
  const _EmptyDepartments();

  @override
  Widget build(BuildContext context) => DsEmptyState(
    icon: Icons.category_outlined,
    title: context.l10n.emptyFeed,
  );
}
