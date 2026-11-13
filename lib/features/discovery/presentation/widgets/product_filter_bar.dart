import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/features/discovery/domain/entities/product_filters.dart';
import 'package:ohara/l10n/app_localizations.dart';

/// The sort and filter row over a product listing — a department or the
/// product results of a search.
///
/// Three chips she can read at a glance: how it is ordered, what narrows it,
/// and a way out once anything is set. Each change is handed straight back
/// through [onChanged]; the listing reloads from page one.
class ProductFilterBar extends StatelessWidget {
  const ProductFilterBar({
    super.key,
    required this.filters,
    required this.onChanged,
  });

  final ProductFilters filters;
  final ValueChanged<ProductFilters> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final narrowing = _narrowingCount(filters);

    return SizedBox(
      height: DsSizes.chipHeight,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: DsSpacing.lg),
        children: [
          DsChip(
            label: productSortLabel(l10n, filters.sort),
            icon: Icons.swap_vert_rounded,
            selected: filters.sort != null,
            onTap: () => _chooseSort(context),
          ),
          DsGaps.hXs,
          DsChip(
            label: l10n.filterTitle,
            icon: Icons.tune_rounded,
            selected: narrowing > 0,
            count: narrowing > 0 ? narrowing : null,
            onTap: () => _openFilters(context),
          ),
          if (!filters.price.isOpen) ...[
            DsGaps.hXs,
            DsChip(
              label: priceBandLabel(l10n, filters.price),
              selected: true,
              onDeleted: () =>
                  onChanged(filters.copyWith(price: const PriceRange())),
            ),
          ],
          if (filters.minRating case final stars?) ...[
            DsGaps.hXs,
            DsChip(
              label: l10n.filterRatingAtLeast(stars),
              selected: true,
              onDeleted: () =>
                  onChanged(filters.copyWith(minRating: () => null)),
            ),
          ],
          if (filters.isActive) ...[
            DsGaps.hXs,
            DsChip(
              label: l10n.filterClear,
              icon: Icons.close_rounded,
              onTap: () => onChanged(ProductFilters.none),
            ),
          ],
        ],
      ),
    );
  }

  static int _narrowingCount(ProductFilters filters) =>
      (filters.price.isOpen ? 0 : 1) + (filters.minRating == null ? 0 : 1);

  Future<void> _chooseSort(BuildContext context) async {
    final l10n = context.l10n;
    // `choose` resolves to null when she backs out, so the default order
    // travels as its own sentinel rather than as null.
    const keepDefault = -1;
    final picked = await DsBottomSheet.choose<int>(
      context,
      title: l10n.filterSortTitle,
      choices: [
        DsSheetChoice(
          value: keepDefault,
          label: productSortLabel(l10n, null),
          icon: filters.sort == null ? Icons.check_rounded : null,
        ),
        for (final sort in ProductSort.values)
          DsSheetChoice(
            value: sort.index,
            label: productSortLabel(l10n, sort),
            icon: filters.sort == sort ? Icons.check_rounded : null,
          ),
      ],
    );
    if (picked == null) return;
    final sort = picked == keepDefault ? null : ProductSort.values[picked];
    if (sort != filters.sort) onChanged(filters.copyWith(sort: () => sort));
  }

  Future<void> _openFilters(BuildContext context) async {
    final result = await DsBottomSheet.show<ProductFilters>(
      context,
      builder: (_) => _FiltersSheet(initial: filters),
    );
    if (result != null && result != filters) onChanged(result);
  }
}

String productSortLabel(AppLocalizations l10n, ProductSort? sort) =>
    switch (sort) {
      null => l10n.filterSortDefault,
      ProductSort.newest => l10n.filterSortNewest,
      ProductSort.bestSelling => l10n.filterSortBestSelling,
      ProductSort.priceAsc => l10n.filterSortPriceAsc,
      ProductSort.priceDesc => l10n.filterSortPriceDesc,
      ProductSort.rating => l10n.filterSortRating,
    };

/// A band's chip text, from its bounds, in Syrian pounds.
String priceBandLabel(AppLocalizations l10n, PriceRange band) {
  // Western digits, as the app prints every price.
  final amount = NumberFormat.decimalPattern('en');
  final min = band.min;
  final max = band.max;
  if (min == null && max == null) return l10n.filterAnyPrice;
  if (min == null) return l10n.filterPriceUpTo(amount.format(max));
  if (max == null) return l10n.filterPriceOver(amount.format(min));
  return l10n.filterPriceRange(amount.format(min), amount.format(max));
}

class _FiltersSheet extends StatefulWidget {
  const _FiltersSheet({required this.initial});

  final ProductFilters initial;

  @override
  State<_FiltersSheet> createState() => _FiltersSheetState();
}

class _FiltersSheetState extends State<_FiltersSheet> {
  late ProductFilters _draft = widget.initial;

  /// Price bands, in SYP. Fixed bands rather than a slider, as on the salon
  /// directory: a slider needs a known maximum, and the dearest piece on the
  /// shelf is not a number anyone should be shown as "the top of the market".
  static const _bands = <PriceRange>[
    PriceRange(),
    PriceRange(max: 10000),
    PriceRange(min: 10000, max: 25000),
    PriceRange(min: 25000, max: 50000),
    PriceRange(min: 50000, max: 100000),
    PriceRange(min: 100000),
  ];

  static const _ratings = <int?>[null, 3, 4];

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return DsSheetScaffold(
      title: l10n.filterTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _section(context, l10n.filterPrice),
          Wrap(
            spacing: DsSpacing.xs,
            runSpacing: DsSpacing.xs,
            children: [
              for (final band in _bands)
                DsChip(
                  label: priceBandLabel(l10n, band),
                  selected: _draft.price == band,
                  onTap: () =>
                      setState(() => _draft = _draft.copyWith(price: band)),
                ),
            ],
          ),
          DsGaps.vLg,
          _section(context, l10n.filterRating),
          Wrap(
            spacing: DsSpacing.xs,
            runSpacing: DsSpacing.xs,
            children: [
              for (final stars in _ratings)
                DsChip(
                  label: stars == null
                      ? l10n.filterAnyRating
                      : l10n.filterRatingAtLeast(stars),
                  selected: _draft.minRating == stars,
                  onTap: () => setState(
                    () => _draft = _draft.copyWith(minRating: () => stars),
                  ),
                ),
            ],
          ),
          DsGaps.vXl,
          Row(
            children: [
              Expanded(
                child: DsButton(
                  label: l10n.filterClear,
                  variant: DsButtonVariant.tonal,
                  // Clears what this sheet narrows; the order is the sort
                  // chip's, and survives.
                  onPressed: () => Navigator.of(context).pop(
                    _draft.copyWith(
                      price: const PriceRange(),
                      minRating: () => null,
                    ),
                  ),
                ),
              ),
              DsGaps.hSm,
              Expanded(
                flex: 2,
                child: PrimaryButton(
                  label: l10n.filterApply,
                  onPressed: () => Navigator.of(context).pop(_draft),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _section(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.only(bottom: DsSpacing.sm),
    child: Text(title, style: context.dsText.tileTitle.bold),
  );
}
