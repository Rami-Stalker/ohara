import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/platform/app_haptics.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/features/rentals/domain/entities/rental.dart';
import 'package:ohara/features/rentals/presentation/providers/rentals_providers.dart';
import 'package:ohara/features/rentals/presentation/widgets/rental_labels.dart';
import 'package:ohara/features/rentals/presentation/widgets/rental_widgets.dart';

/// «تأجير الفساتين والأزياء» — the directory.
///
/// It opens on *pieces*, not shops, because the question a renter arrives with
/// is about a dress — «فستان سهرة، مقاس ٣٨، لعرس الخميس» — and only then about
/// who lends it. Shops are one tap away, over the same filters, so switching
/// never loses her size and her dates.
class RentalsScreen extends ConsumerStatefulWidget {
  const RentalsScreen({super.key});

  @override
  ConsumerState<RentalsScreen> createState() => _RentalsScreenState();
}

class _RentalsScreenState extends ConsumerState<RentalsScreen> {
  final _scroll = ScrollController();
  final _search = TextEditingController();
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.hasClients &&
          _scroll.position.pixels >= _scroll.position.maxScrollExtent - 500) {
        ref.read(rentalDirectoryProvider.notifier).loadMore();
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _onSearch(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) {
        ref.read(rentalDirectoryProvider.notifier).search(value.trim());
      }
    });
  }

  void _apply(RentalFilters filters) =>
      unawaited(ref.read(rentalDirectoryProvider.notifier).apply(filters));

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final state = ref.watch(rentalDirectoryProvider);
    final pieces = state.view == RentalDirectoryView.pieces;

    return Scaffold(
      backgroundColor: c.background,
      appBar: OharaAppBar(
        title: l10n.rentalsTitle,
        actions: [
          DsIconButton(
            icon: Icons.event_available_rounded,
            tooltip: l10n.rentalMyRentals,
            variant: DsIconButtonVariant.ghost,
            onPressed: () => unawaited(context.push(RoutePaths.rentalBookings)),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(rentalDirectoryProvider.notifier).load(),
        child: CustomScrollView(
          controller: _scroll,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  DsSpacing.lg,
                  DsSpacing.sm,
                  DsSpacing.lg,
                  DsSpacing.xs,
                ),
                child: DsInputField(
                  controller: _search,
                  hint: l10n.rentalsSearchHint,
                  prefixIcon: const Icon(Icons.search_rounded),
                  textInputAction: TextInputAction.search,
                  onChanged: _onSearch,
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: DsSpacing.lg),
                child: SegmentedButton<RentalDirectoryView>(
                  segments: [
                    ButtonSegment(
                      value: RentalDirectoryView.pieces,
                      icon: const Icon(Icons.checkroom_rounded),
                      label: Text(l10n.rentalPieces),
                    ),
                    ButtonSegment(
                      value: RentalDirectoryView.shops,
                      icon: const Icon(Icons.storefront_rounded),
                      label: Text(l10n.rentalShops),
                    ),
                  ],
                  selected: {state.view},
                  showSelectedIcon: false,
                  onSelectionChanged: (value) {
                    AppHaptics.selection();
                    unawaited(
                      ref
                          .read(rentalDirectoryProvider.notifier)
                          .setView(value.first),
                    );
                  },
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: _filterBar(context, state.filters, pieces),
            ),
            SliverToBoxAdapter(child: _categoryStrip(context, state.filters)),
            if (state.isLoading)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: DsLoadingIndicator()),
              )
            else if (state.error != null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: DsErrorState(
                  message: l10n.rentalsLoadError,
                  onRetry: () =>
                      ref.read(rentalDirectoryProvider.notifier).load(),
                ),
              )
            else if (state.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: DsEmptyState(
                  icon: Icons.checkroom_outlined,
                  title: state.filters.isEmpty
                      ? l10n.rentalsNoneYet
                      : l10n.rentalsNoMatch,
                  message: state.filters.isEmpty
                      ? l10n.rentalsComingSoon
                      : l10n.rentalsWidenFilters,
                ),
              )
            else if (pieces)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  DsSpacing.lg,
                  DsSpacing.sm,
                  DsSpacing.lg,
                  DsSpacing.xxxl,
                ),
                sliver: SliverGrid.builder(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 240,
                    mainAxisSpacing: DsSpacing.md,
                    crossAxisSpacing: DsSpacing.md,
                    childAspectRatio: 0.58,
                  ),
                  itemCount: state.items.length,
                  itemBuilder: (context, index) {
                    final item = state.items[index];
                    return RentalItemCard(
                      item: item,
                      onTap: () => unawaited(
                        context.push(RoutePaths.rentalItemOf(item.id)),
                      ),
                    );
                  },
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  DsSpacing.lg,
                  DsSpacing.sm,
                  DsSpacing.lg,
                  DsSpacing.xxxl,
                ),
                sliver: SliverList.separated(
                  itemCount: state.shops.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: DsSpacing.md),
                  itemBuilder: (context, index) {
                    final shop = state.shops[index];
                    return RentalShopCard(
                      shop: shop,
                      onTap: () => unawaited(
                        context.push(RoutePaths.rentalShopOf(shop.slug)),
                      ),
                    );
                  },
                ),
              ),
            if (state.isLoadingMore)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(DsSpacing.lg),
                  child: Center(child: DsLoadingIndicator()),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Dates and size — the two filters that decide whether a dress is any use
  /// to her at all. Only meaningful for pieces; shops ignore them.
  Widget _filterBar(BuildContext context, RentalFilters filters, bool pieces) {
    final l10n = context.l10n;
    if (!pieces) return const SizedBox(height: DsSpacing.xs);
    final hasDates = filters.startDate != null && filters.endDate != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        DsSpacing.lg,
        DsSpacing.sm,
        DsSpacing.lg,
        0,
      ),
      child: Wrap(
        spacing: DsSpacing.xs,
        runSpacing: DsSpacing.xxs,
        children: [
          DsChip(
            icon: Icons.date_range_rounded,
            label: hasDates
                ? RentalLabels.range(l10n, filters.startDate!, filters.endDate!)
                : l10n.rentalFilterDates,
            selected: hasDates,
            onTap: () => unawaited(_pickDates(filters)),
            onDeleted: hasDates
                ? () => _apply(filters.copyWith(clearDates: true))
                : null,
          ),
          DsChip(
            icon: Icons.straighten_rounded,
            label: filters.size == null
                ? l10n.rentalFilterSize
                : l10n.rentalSizeLabel(filters.size!),
            selected: filters.size != null,
            onTap: () => unawaited(_pickSize(filters)),
            onDeleted: filters.size != null
                ? () => _apply(filters.copyWith(clearSize: true))
                : null,
          ),
          DsChip(
            icon: Icons.sort_rounded,
            label: switch (filters.sort) {
              'price_asc' => l10n.rentalSortCheapest,
              'price_desc' => l10n.rentalSortPriciest,
              'newest' => l10n.rentalSortNewest,
              'rating' => l10n.rentalSortRating,
              _ => l10n.rentalSortPopular,
            },
            selected: filters.sort != null,
            onTap: () => unawaited(_pickSort(filters)),
          ),
        ],
      ),
    );
  }

  Widget _categoryStrip(BuildContext context, RentalFilters filters) {
    final l10n = context.l10n;
    return SizedBox(
      height: 52,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(
          DsSpacing.lg,
          DsSpacing.xs,
          DsSpacing.lg,
          0,
        ),
        itemCount: RentalCategory.values.length + 1,
        separatorBuilder: (_, _) => const SizedBox(width: DsSpacing.xs),
        itemBuilder: (context, index) {
          if (index == 0) {
            return DsChip(
              label: l10n.rentalAll,
              selected: filters.category == null,
              onTap: () => _apply(filters.copyWith(clearCategory: true)),
            );
          }
          final category = RentalCategory.values[index - 1];
          return DsChip(
            label: RentalLabels.category(l10n, category),
            selected: filters.category == category,
            onTap: () {
              AppHaptics.selection();
              _apply(filters.copyWith(category: category));
            },
          );
        },
      ),
    );
  }

  Future<void> _pickDates(RentalFilters filters) async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
      helpText: context.l10n.rentalFilterDatesHelp,
    );
    if (picked == null) return;
    _apply(
      filters.copyWith(
        startDate: RentalLabels.format(picked.start),
        endDate: RentalLabels.format(picked.end),
      ),
    );
  }

  Future<void> _pickSize(RentalFilters filters) async {
    final controller = TextEditingController(text: filters.size);
    final l10n = context.l10n;
    const common = [
      'XS',
      'S',
      'M',
      'L',
      'XL',
      '36',
      '38',
      '40',
      '42',
      '44',
      '46',
    ];
    final size = await DsBottomSheet.show<String>(
      context,
      builder: (sheet) => DsSheetScaffold(
        title: l10n.rentalFilterSize,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: DsSpacing.xs,
              runSpacing: DsSpacing.xs,
              children: [
                for (final option in common)
                  DsChip(
                    label: option,
                    selected: filters.size == option,
                    onTap: () => Navigator.of(sheet).pop(option),
                  ),
              ],
            ),
            DsGaps.vMd,
            DsInputField(
              controller: controller,
              hint: l10n.rentalSizeOther,
              textInputAction: TextInputAction.done,
              onSubmitted: (value) => Navigator.of(sheet).pop(value.trim()),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (size == null) return;
    _apply(
      size.isEmpty
          ? filters.copyWith(clearSize: true)
          : filters.copyWith(size: size),
    );
  }

  Future<void> _pickSort(RentalFilters filters) async {
    final l10n = context.l10n;
    final options = {
      'popular': l10n.rentalSortPopular,
      'price_asc': l10n.rentalSortCheapest,
      'price_desc': l10n.rentalSortPriciest,
      'rating': l10n.rentalSortRating,
      'newest': l10n.rentalSortNewest,
    };
    final sort = await DsBottomSheet.choose<String>(
      context,
      title: l10n.rentalSort,
      choices: [
        for (final entry in options.entries)
          DsSheetChoice(
            value: entry.key,
            label: entry.value,
            icon: (filters.sort ?? 'popular') == entry.key
                ? Icons.check_rounded
                : null,
          ),
      ],
    );
    if (sort != null) _apply(filters.copyWith(sort: sort));
  }
}
