import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/features/seller_products/domain/entities/managed_product.dart';
import 'package:ohara/features/seller_products/domain/entities/product_status.dart';
import 'package:ohara/features/seller_products/presentation/providers/seller_products_providers.dart';
import 'package:ohara/features/seller_products/presentation/widgets/bulk_change_sheet.dart';
import 'package:ohara/features/seller_products/presentation/widgets/managed_product_card.dart';
import 'package:ohara/features/seller_products/presentation/widgets/product_status_chip.dart';
import 'package:ohara/features/team_buys/presentation/widgets/team_buy_card.dart';

class MyProductsScreen extends ConsumerWidget {
  const MyProductsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(myProductsNotifierProvider);
    final notifier = ref.read(myProductsNotifierProvider.notifier);
    final standings = ref.watch(pricePositionsProvider).value ?? const {};

    // A price she just changed should move her standing with it.
    ref.listen(myProductsNotifierProvider.select((s) => s.products), (
      previous,
      next,
    ) {
      if (previous != null && previous != next) {
        ref.invalidate(pricePositionsProvider);
      }
    });

    ref.listen(myProductsNotifierProvider.select((s) => s.error), (_, error) {
      if (error != null) {
        DsSnackbar.show(context, message: error, type: DsSnackbarType.error);
      }
    });

    final palette = context.atelier;
    final l10n = context.l10n;

    return OharaScrollPage(
      background: const SellerAtelierBackground(),
      backgroundColor: palette.background,
      bottom: state.selecting
          ? _SelectionBar(
              count: state.selected.length,
              busy: state.isBulkSaving,
              onSelectAll: notifier.selectAllShown,
              onCancel: notifier.stopSelecting,
              onEdit: () => _applyBulk(context, ref),
            )
          : null,
      floatingActionButton: state.selecting
          ? null
          : FloatingActionButton.extended(
        // l10n-ignore: a record id, matched server-side
        heroTag: 'new-product',
        onPressed: () => context.push(RoutePaths.productForm),
        backgroundColor: palette.primary,
        foregroundColor: palette.onPrimary,
        icon: const Icon(Icons.add),
        label: Text(l10n.sellerNewProduct),
      ),
      slivers: [
        AtelierAppBar(
          icon: Icons.local_mall_rounded,
          title: l10n.myProducts,
          showBack: true,
          actions: [
            if (!state.selecting && state.products.isNotEmpty)
              IconButton(
                tooltip: l10n.sellerBulkSelect,
                icon: const Icon(Icons.checklist_rounded),
                onPressed: notifier.startSelecting,
              ),
          ],
        ),
        // Air between the banner and the page.
        DsGaps.sliverMd,
        SliverToBoxAdapter(
          child: _FilterBar(
            selected: state.statusFilter,
            onSelect: notifier.setFilter,
          ),
        ),
        if (state.isLoading && state.products.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: DsLoadingIndicator(),
          )
        else if (state.isEmpty)
          const SliverFillRemaining(hasScrollBody: false, child: _EmptyState())
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              atelierGutter(context),
              DsSpacing.lg,
              atelierGutter(context),
              DsSizes.bottomSafeGap + DsSpacing.xxl,
            ),
            sliver: SliverList.separated(
              itemCount: state.products.length,
              separatorBuilder: (_, _) => const SizedBox(height: DsSpacing.md),
              itemBuilder: (_, i) {
                final product = state.products[i];
                return ManagedProductCard(
                  product: product,
                  standing: standings[product.id],
                  isMutating: state.mutatingId == product.id,
                  selecting: state.selecting,
                  selected: state.selected.contains(product.id),
                  onToggleSelected: product.status == ProductStatus.archived
                      ? null
                      : () => notifier.toggleSelected(product),
                  onAction: (action) =>
                      _handleAction(context, ref, product, action),
                );
              },
            ),
          ),
      ],
    );
  }

  Future<void> _applyBulk(BuildContext context, WidgetRef ref) async {
    final notifier = ref.read(myProductsNotifierProvider.notifier);
    final state = ref.read(myProductsNotifierProvider);
    if (state.selected.isEmpty) return;
    final sample = state.products
        .where((p) => state.selected.contains(p.id))
        .firstOrNull;
    final change = await BulkChangeSheet.show(
      context,
      count: state.selected.length,
      sample: sample,
    );
    if (change == null) return;
    final outcome = await notifier.applyBulk(change);
    if (outcome == null || !context.mounted) return;
    final l10n = context.l10n;
    DsSnackbar.show(
      context,
      message: outcome.clearedCompareAt == 0
          ? l10n.sellerBulkDone(outcome.updated)
          : '${l10n.sellerBulkDone(outcome.updated)} · '
                '${l10n.sellerBulkClearedSale(outcome.clearedCompareAt)}',
      type: DsSnackbarType.success,
    );
  }

  Future<void> _handleAction(
    BuildContext context,
    WidgetRef ref,
    ManagedProduct product,
    ProductCardAction action,
  ) async {
    final notifier = ref.read(myProductsNotifierProvider.notifier);
    final l10n = context.l10n;

    switch (action) {
      case ProductCardAction.edit:
        await context.push(RoutePaths.productForm, extra: product);
      case ProductCardAction.publish:
        await notifier.changeStatus(product.id, ProductStatus.active);
      case ProductCardAction.pause:
        await notifier.changeStatus(product.id, ProductStatus.paused);
      case ProductCardAction.draft:
        await notifier.changeStatus(product.id, ProductStatus.draft);

      case ProductCardAction.restock:
        final delta = await _askForStockDelta(context, product);
        if (delta == null) return;
        if (await notifier.adjustStock(product.id, delta) && context.mounted) {
          DsSnackbar.show(
            context,
            message: l10n.productStockUpdated,
            type: DsSnackbarType.success,
          );
        }

      case ProductCardAction.teamPrice:
        await showTeamTermsSheet(
          context,
          offerId: product.id,
          regularPrice: product.price.format(),
        );

      case ProductCardAction.remove:
        final confirmed = await DsBottomSheet.show<bool>(
          context,
          builder: (sheetContext) => DsSheetScaffold(
            title: l10n.productArchiveQuestion(product.title),
            subtitle: l10n.productArchiveBlurb,
            child: Column(
              children: [
                DsButton(
                  label: l10n.productArchive,
                  variant: DsButtonVariant.danger,
                  icon: Icons.remove_shopping_cart_outlined,
                  onPressed: () => Navigator.of(sheetContext).pop(true),
                ),
                const SizedBox(height: DsSpacing.sm),
                DsButton(
                  label: l10n.cancel,
                  variant: DsButtonVariant.ghost,
                  onPressed: () => Navigator.of(sheetContext).pop(false),
                ),
              ],
            ),
          ),
        );
        if (confirmed != true) return;
        if (await notifier.archive(product.id) && context.mounted) {
          DsSnackbar.show(
            context,
            message: l10n.productArchived,
            type: DsSnackbarType.success,
          );
        }
    }
  }

  /// Asks for a change in stock, not a new total.
  ///
  /// `POST /seller/offers/:id/stock` takes a signed delta so two restocks
  /// arriving at once add up instead of one overwriting the other — and
  /// because a woman unpacking a delivery counts what she put on the shelf,
  /// not what is now on it.
  Future<int?> _askForStockDelta(
    BuildContext context,
    ManagedProduct product,
  ) async {
    final controller = TextEditingController();
    final l10n = context.l10n;

    final delta = await DsBottomSheet.show<int>(
      context,
      builder: (sheetContext) => DsSheetScaffold(
        title: l10n.productRestock,
        subtitle: '${product.title} · ${l10n.sellerStock('${product.stock}')}',
        child: StatefulBuilder(
          builder: (innerContext, setSheetState) {
            final typed = int.tryParse(controller.text.trim()) ?? 0;
            return Column(
              children: [
                DsInputField(
                  controller: controller,
                  label: l10n.productRestockAmount,
                  keyboardType: const TextInputType.numberWithOptions(
                    signed: true,
                  ),
                  autofocus: true,
                  onChanged: (_) => setSheetState(() {}),
                ),
                const SizedBox(height: DsSpacing.sm),
                Text(
                  l10n.sellerStock('${product.stock + typed}'),
                  style: context.dsText.bodySmall.tint(
                    product.stock + typed < 0
                        ? context.atelier.critical
                        : context.atelier.muted,
                  ),
                ),
                const SizedBox(height: DsSpacing.md),
                DsButton(
                  label: l10n.saveChanges,
                  onPressed: typed == 0 || product.stock + typed < 0
                      ? null
                      : () => Navigator.of(sheetContext).pop(typed),
                ),
              ],
            );
          },
        ),
      ),
    );

    controller.dispose();
    return delta;
  }
}

/// At the foot while she is picking: how many, all of them, cancel, and the
/// one button that opens the change.
class _SelectionBar extends StatelessWidget {
  const _SelectionBar({
    required this.count,
    required this.busy,
    required this.onSelectAll,
    required this.onCancel,
    required this.onEdit,
  });

  final int count;
  final bool busy;
  final VoidCallback onSelectAll;
  final VoidCallback onCancel;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final palette = context.atelier;
    final l10n = context.l10n;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        DsSpacing.md,
        DsSpacing.sm,
        DsSpacing.md,
        DsSpacing.md,
      ),
      decoration: BoxDecoration(
        color: palette.surface,
        border: Border(top: BorderSide(color: palette.line)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.sellerBulkCount(count),
                    style: context.dsText.labelStrong.tint(palette.ink),
                  ),
                  Wrap(
                    children: [
                      TextButton(
                        onPressed: busy ? null : onSelectAll,
                        child: Text(l10n.sellerBulkSelectAll),
                      ),
                      TextButton(
                        onPressed: busy ? null : onCancel,
                        child: Text(
                          l10n.cancel,
                          style: context.dsText.body.tint(palette.muted),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            DsButton(
              label: l10n.sellerBulkEdit,
              icon: Icons.tune_rounded,
              isExpanded: false,
              isLoading: busy,
              onPressed: count == 0 || busy ? null : onEdit,
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.selected, required this.onSelect});

  final ProductStatus? selected;
  final ValueChanged<ProductStatus?> onSelect;

  @override
  Widget build(BuildContext context) {
    return AtelierBeads<ProductStatus?>(
      padding: EdgeInsets.symmetric(horizontal: atelierGutter(context)),
      selected: selected,
      onSelected: onSelect,
      options: [
        (value: null, label: context.l10n.all, count: null),
        for (final status in ProductStatus.values)
          (value: status, label: status.labelOf(context.l10n), count: null),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final palette = context.atelier;
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.all(DsSpacing.xl),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 78,
            height: 78,
            decoration: BoxDecoration(
              color: palette.primarySoft,
              borderRadius: DsRadius.borderXl,
              border: Border.all(color: palette.line),
            ),
            child: Icon(
              Icons.inventory_2_outlined,
              size: 36,
              color: palette.primary,
            ),
          ),
          const SizedBox(height: DsSpacing.md),
          Text(
            l10n.sellerNoProductsYet,
            style: context.dsText.cardTitle.bold.tint(palette.ink),
          ),
          const SizedBox(height: DsSpacing.xs),
          Text(
            l10n.sellerNoProductsBlurb,
            textAlign: TextAlign.center,
            style: context.dsText.body.tint(palette.muted),
          ),
        ],
      ),
    );
  }
}
