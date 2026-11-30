import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/media/authorized_media_image.dart';
import 'package:ohara/core/media/media_variants.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/core/shared/services/share_links.dart';
import 'package:ohara/core/shared/services/share_service.dart';
import 'package:ohara/features/rentals/domain/entities/rental.dart';
import 'package:ohara/features/rentals/presentation/providers/rentals_providers.dart';
import 'package:ohara/features/rentals/presentation/widgets/rental_labels.dart';
import 'package:ohara/features/rentals/presentation/widgets/rental_widgets.dart';

/// One piece: the photographs, what renting it costs and holds, the sizes
/// with real measurements, and how those sizes ran for the women who wore it.
class RentalItemScreen extends ConsumerStatefulWidget {
  const RentalItemScreen({super.key, required this.itemId});

  final String itemId;

  @override
  ConsumerState<RentalItemScreen> createState() => _RentalItemScreenState();
}

class _RentalItemScreenState extends ConsumerState<RentalItemScreen> {
  String? _size;
  int _photo = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final async = ref.watch(rentalItemProvider(widget.itemId));
    return Scaffold(
      backgroundColor: c.background,
      appBar: OharaAppBar(
        title: async.value?.title ?? '',
        actions: [
          DsIconButton(
            icon: Icons.ios_share_rounded,
            tooltip: l10n.rentalShare,
            variant: DsIconButtonVariant.ghost,
            onPressed: () {
              final item = async.value;
              if (item == null) return;
              unawaited(
                ShareService.link(
                  context: context,
                  url: ShareLinks.rentalItem(item.id),
                  text: '${item.title} — ${item.shop?.name ?? ''}',
                  imageUrl: item.media.firstOrNull?.url,
                ),
              );
            },
          ),
        ],
      ),
      body: async.when(
        loading: () => const Center(child: DsLoadingIndicator()),
        error: (_, _) => DsErrorState(
          message: l10n.rentalItemLoadError,
          onRetry: () => ref.invalidate(rentalItemProvider(widget.itemId)),
        ),
        data: (item) => _content(context, item),
      ),
      bottomNavigationBar: async.maybeWhen(
        data: (item) => SafeArea(
          minimum: const EdgeInsets.all(DsSpacing.lg),
          child: DsButton(
            label: item.rentableVariants.isEmpty
                ? l10n.rentalNotAvailable
                : l10n.rentalChooseDates,
            icon: Icons.event_available_rounded,
            onPressed:
                item.rentableVariants.isEmpty ||
                    item.shop?.status.isLive == false
                ? null
                : () => unawaited(
                    context.push(
                      RoutePaths.rentalItemBookOf(item.id, size: _size),
                    ),
                  ),
          ),
        ),
        orElse: () => null,
      ),
    );
  }

  Widget _content(BuildContext context, RentalItem item) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final shop = item.shop;
    final media = item.media;
    final fitTotal = item.fitSummary.values.fold<int>(0, (a, b) => a + b);
    return ListView(
      padding: const EdgeInsets.only(bottom: DsSpacing.xl),
      children: [
        AspectRatio(
          aspectRatio: 3 / 4,
          child: media.isEmpty
              ? DecoratedBox(
                  decoration: BoxDecoration(gradient: context.primaryGradient),
                  child: Icon(
                    Icons.checkroom_rounded,
                    size: 64,
                    color: c.onPrimary,
                  ),
                )
              : Stack(
                  children: [
                    PageView.builder(
                      itemCount: media.length,
                      onPageChanged: (index) => setState(() => _photo = index),
                      itemBuilder: (context, index) => AuthorizedMediaImage(
                        url: media[index].url,
                        blurHash: media[index].blurHash,
                        variantWidth: MediaVariants.medium,
                        fallback: ColoredBox(color: c.surfaceVariant),
                      ),
                    ),
                    if (media.length > 1)
                      PositionedDirectional(
                        bottom: DsSpacing.sm,
                        end: DsSpacing.sm,
                        child: DsBadge(
                          label: '${_photo + 1}/${media.length}',
                          tone: DsBadgeTone.neutral,
                          solid: true,
                        ),
                      ),
                  ],
                ),
        ),
        Padding(
          padding: const EdgeInsets.all(DsSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                RentalLabels.category(l10n, item.category),
                style: context.dsText.caption.semibold.tint(c.primary),
              ),
              DsGaps.vXxs,
              Text(
                item.title,
                style: context.dsText.sectionTitle.tint(c.onSurface),
              ),
              if (item.designer != null || item.color != null) ...[
                DsGaps.vXxs,
                Text(
                  [item.designer, item.color].whereType<String>().join(' · '),
                  style: context.dsText.body.tint(c.onSurfaceVariant),
                ),
              ],
              DsGaps.vSm,
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.rentalPriceForDays(
                        item.price.format(),
                        item.basePeriodDays,
                      ),
                      style: DsTypography.price(
                        c.price,
                        size: DsTypography.titleSmall,
                      ),
                    ),
                  ),
                  RatingPill(rating: item.rating, count: item.reviewsCount),
                ],
              ),
              DsGaps.vMd,
              _Facts(item: item),
              DsGaps.vLg,
              Text(
                l10n.rentalSizes,
                style: context.dsText.cardTitle.tint(c.onSurface),
              ),
              DsGaps.vSm,
              Wrap(
                spacing: DsSpacing.xs,
                runSpacing: DsSpacing.xs,
                children: [
                  for (final variant in item.rentableVariants)
                    DsChip(
                      label: variant.size,
                      selected: _size == variant.size,
                      onTap: () => setState(
                        () =>
                            _size = _size == variant.size ? null : variant.size,
                      ),
                    ),
                ],
              ),
              if (_selectedVariant(item)?.hasMeasurements ?? false) ...[
                DsGaps.vSm,
                _Measurements(variant: _selectedVariant(item)!),
              ],
              if (item.sizeNotes != null) ...[
                DsGaps.vXs,
                Text(
                  item.sizeNotes!,
                  style: context.dsText.caption.tint(c.onSurfaceVariant),
                ),
              ],
              if (fitTotal > 0) ...[
                DsGaps.vMd,
                _FitSummary(summary: item.fitSummary, total: fitTotal),
              ],
              if (item.description != null) ...[
                DsGaps.vLg,
                Text(
                  item.description!,
                  style: context.dsText.body.tint(c.onSurface),
                ),
              ],
              if (item.includes != null) ...[
                DsGaps.vMd,
                _Note(
                  icon: Icons.inventory_2_outlined,
                  title: l10n.rentalIncludes,
                  body: item.includes!,
                ),
              ],
              if (item.material != null) ...[
                DsGaps.vSm,
                _Note(
                  icon: Icons.texture_rounded,
                  title: l10n.rentalMaterial,
                  body: item.material!,
                ),
              ],
              if (item.careNotes != null) ...[
                DsGaps.vSm,
                _Note(
                  icon: Icons.dry_cleaning_outlined,
                  title: l10n.rentalCare,
                  body: item.careNotes!,
                ),
              ],
              if (shop != null) ...[
                DsGaps.vLg,
                SurfaceCard(
                  onTap: () => unawaited(
                    context.push(RoutePaths.rentalShopOf(shop.slug)),
                  ),
                  padding: const EdgeInsets.all(DsSpacing.md),
                  child: Row(
                    children: [
                      Icon(Icons.storefront_rounded, color: c.primary),
                      const SizedBox(width: DsSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              shop.name,
                              style: context.dsText.tileTitle.semibold.tint(
                                c.onSurface,
                              ),
                            ),
                            Text(
                              shop.area,
                              style: context.dsText.caption.tint(
                                c.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      RatingPill(rating: shop.rating, count: shop.reviewsCount),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  RentalVariant? _selectedVariant(RentalItem item) =>
      item.rentableVariants.where((v) => v.size == _size).firstOrNull;
}

/// The money, all of it, before she chooses anything: the price and what it
/// covers, the deposit she leaves, each extra day, and the late fee.
class _Facts extends StatelessWidget {
  const _Facts({required this.item});

  final RentalItem item;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    Widget row(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: DsSpacing.xxs),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: context.dsText.body.tint(c.onSurfaceVariant),
            ),
          ),
          Text(value, style: context.dsText.body.semibold.tint(c.onSurface)),
        ],
      ),
    );
    return SurfaceCard(
      padding: const EdgeInsets.all(DsSpacing.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          row(
            l10n.rentalDeposit,
            item.deposit.isZero ? l10n.rentalNoDeposit : item.deposit.format(),
          ),
          row(
            l10n.rentalExtraDay,
            item.extraDayPrice == null
                ? l10n.rentalNoExtraDays(item.basePeriodDays)
                : item.extraDayPrice!.format(),
          ),
          if (item.lateFeePerDay != null)
            row(l10n.rentalLateFee, item.lateFeePerDay!.format()),
          if (item.retailValue != null)
            row(l10n.rentalRetailValue, item.retailValue!.format()),
        ],
      ),
    );
  }
}

class _Measurements extends StatelessWidget {
  const _Measurements({required this.variant});

  final RentalVariant variant;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final parts = [
      if (variant.bustCm != null) l10n.rentalBust(variant.bustCm!),
      if (variant.waistCm != null) l10n.rentalWaist(variant.waistCm!),
      if (variant.hipsCm != null) l10n.rentalHips(variant.hipsCm!),
      if (variant.lengthCm != null) l10n.rentalLength(variant.lengthCm!),
    ];
    return Row(
      children: [
        Icon(Icons.straighten_rounded, size: 16, color: c.primary),
        const SizedBox(width: DsSpacing.xs),
        Expanded(
          child: Text(
            parts.join(' · '),
            style: context.dsText.caption.tint(c.onSurface),
          ),
        ),
      ],
    );
  }
}

class _FitSummary extends StatelessWidget {
  const _FitSummary({required this.summary, required this.total});

  final Map<String, int> summary;
  final int total;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    return SurfaceCard(
      padding: const EdgeInsets.all(DsSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            l10n.rentalHowItFits(total),
            style: context.dsText.tileTitle.semibold.tint(c.onSurface),
          ),
          DsGaps.vXs,
          for (final key in const ['small', 'true', 'large'])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  SizedBox(
                    width: 96,
                    child: Text(
                      RentalLabels.fit(l10n, key),
                      style: context.dsText.caption,
                    ),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: DsRadius.borderMd,
                      child: LinearProgressIndicator(
                        value: (summary[key] ?? 0) / total,
                        minHeight: 6,
                        backgroundColor: c.surfaceVariant,
                        color: c.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: DsSpacing.xs),
                  Text(
                    '${summary[key] ?? 0}',
                    style: context.dsText.micro.tint(c.onSurfaceVariant),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: c.primary),
        const SizedBox(width: DsSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: context.dsText.tileTitle.semibold.tint(c.onSurface),
              ),
              Text(body, style: context.dsText.body.tint(c.onSurfaceVariant)),
            ],
          ),
        ),
      ],
    );
  }
}
