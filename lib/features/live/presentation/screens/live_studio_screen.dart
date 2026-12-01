import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/errors/app_exception.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/features/live/presentation/live_providers.dart';
import 'package:ohara/features/live/presentation/screens/live_feed_screen.dart';
import 'package:ohara/features/live/presentation/widgets/live_thumb.dart';
import 'package:ohara/features/seller_products/domain/entities/managed_product.dart';
import 'package:ohara/features/seller_products/domain/entities/product_status.dart';
import 'package:ohara/features/seller_store/presentation/providers/seller_store_providers.dart';

/// Same bounds as the server's: a shop window, not the whole shop.
const _maxProducts = 20;
const _discountMin = 5;
const _discountMax = 70;

/// «استوديو البث» — her streams, and a new one.
class LiveStudioScreen extends ConsumerWidget {
  const LiveStudioScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final mine = ref.watch(myLiveStreamsProvider);
    return Scaffold(
      backgroundColor: c.background,
      appBar: OharaAppBar(title: l10n.liveStudioTitle),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const LiveCreateScreen()),
        ),
        icon: const Icon(Icons.videocam_rounded),
        label: Text(l10n.liveNew),
      ),
      body: mine.when(
        loading: () => const Center(child: DsLoadingIndicator()),
        error: (_, _) => DsErrorState(
          message: l10n.liveLoadFailed,
          onRetry: () => ref.invalidate(myLiveStreamsProvider),
        ),
        data: (streams) => streams.isEmpty
            ? DsEmptyState(
                icon: Icons.videocam_outlined,
                title: l10n.liveStudioEmptyTitle,
                message: l10n.liveStudioEmptyMessage,
              )
            : ListView(
                padding: const EdgeInsets.all(DsSpacing.md),
                children: [
                  for (final stream in streams) LiveStreamTile(stream: stream),
                ],
              ),
      ),
    );
  }
}

/// Title, pieces, when, and an optional live-only discount.
class LiveCreateScreen extends ConsumerStatefulWidget {
  const LiveCreateScreen({super.key});

  @override
  ConsumerState<LiveCreateScreen> createState() => _LiveCreateScreenState();
}

class _LiveCreateScreenState extends ConsumerState<LiveCreateScreen> {
  final _title = TextEditingController();
  final Set<String> _picked = {};
  DateTime? _scheduledAt;
  bool _discountOn = false;
  double _discount = 15;
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      firstDate: now,
      lastDate: now.add(const Duration(days: 30)),
      initialDate: _scheduledAt ?? now,
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(
        _scheduledAt ?? now.add(const Duration(hours: 1)),
      ),
    );
    if (time == null || !mounted) return;
    setState(() {
      _scheduledAt = DateTime(
        day.year,
        day.month,
        day.day,
        time.hour,
        time.minute,
      );
    });
  }

  Future<void> _create() async {
    final l10n = context.l10n;
    final title = _title.text.trim();
    if (title.length < 3) {
      DsSnackbar.error(context, l10n.liveTitleTooShort);
      return;
    }
    if (_picked.isEmpty) {
      DsSnackbar.error(context, l10n.livePickProducts);
      return;
    }
    final when = _scheduledAt;
    if (when != null && when.isBefore(DateTime.now())) {
      DsSnackbar.error(context, l10n.liveScheduleInPast);
      return;
    }
    setState(() => _saving = true);
    try {
      final stream = await ref
          .read(liveDataSourceProvider)
          .create(
            title: title,
            offerIds: _picked.toList(),
            scheduledAt: when,
            liveDiscountPercent: _discountOn ? _discount.round() : null,
          );
      ref
        ..invalidate(myLiveStreamsProvider)
        ..invalidate(liveFeedProvider);
      if (!mounted) return;
      context.pushReplacement(RoutePaths.liveStreamOf(stream.id));
    } catch (error) {
      if (mounted) {
        DsSnackbar.error(
          context,
          error is AppException ? error.message : l10n.liveActionFailed,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _toggle(ManagedProduct product) {
    setState(() {
      if (!_picked.remove(product.id) && _picked.length < _maxProducts) {
        _picked.add(product.id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final listings = ref.watch(saleCandidatesProvider);
    final when = _scheduledAt;
    return Scaffold(
      backgroundColor: c.background,
      appBar: OharaAppBar(title: l10n.liveNew),
      body: ListView(
        padding: const EdgeInsets.all(DsSpacing.md),
        children: [
          DsInputField(
            controller: _title,
            label: l10n.liveTitleLabel,
            hint: l10n.liveTitleHint,
            maxLength: 80,
          ),
          DsGaps.vMd,
          SurfaceCard(
            padding: const EdgeInsets.all(DsSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.liveWhenLabel,
                  style: context.dsText.labelStrong.tint(c.onSurface),
                ),
                DsGaps.vXs,
                Wrap(
                  spacing: DsSpacing.xs,
                  children: [
                    ChoiceChip(
                      label: Text(l10n.liveWhenNow),
                      selected: when == null,
                      onSelected: (_) => setState(() => _scheduledAt = null),
                    ),
                    ChoiceChip(
                      label: Text(
                        when == null
                            ? l10n.liveWhenLater
                            : MaterialLocalizations.of(
                                context,
                              ).formatMediumDate(when),
                      ),
                      selected: when != null,
                      onSelected: (_) => _pickTime(),
                    ),
                  ],
                ),
                if (when != null)
                  Text(
                    MaterialLocalizations.of(
                      context,
                    ).formatTimeOfDay(TimeOfDay.fromDateTime(when)),
                    style: context.dsText.caption.tint(c.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          DsGaps.vMd,
          SurfaceCard(
            padding: const EdgeInsets.all(DsSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: _discountOn,
                  onChanged: (on) => setState(() => _discountOn = on),
                  title: Text(
                    l10n.liveDiscountLabel,
                    style: context.dsText.labelStrong.tint(c.onSurface),
                  ),
                  subtitle: Text(
                    l10n.liveDiscountExplainer,
                    style: context.dsText.caption.tint(c.onSurfaceVariant),
                  ),
                ),
                if (_discountOn) ...[
                  Slider(
                    value: _discount,
                    min: _discountMin.toDouble(),
                    max: _discountMax.toDouble(),
                    divisions: (_discountMax - _discountMin) ~/ 5,
                    label: l10n.liveOfferBadge(_discount.round()),
                    onChanged: (value) => setState(() => _discount = value),
                  ),
                  Text(
                    l10n.liveOfferBadge(_discount.round()),
                    textAlign: TextAlign.center,
                    style: context.dsText.bodyStrong.tint(c.success),
                  ),
                ],
              ],
            ),
          ),
          DsGaps.vMd,
          Text(
            l10n.livePickedCount(_picked.length, _maxProducts),
            style: context.dsText.labelStrong.tint(c.onSurface),
          ),
          DsGaps.vXs,
          listings.when(
            loading: () => const Center(child: DsLoadingIndicator()),
            error: (_, _) => DsErrorState(
              message: l10n.liveLoadFailed,
              onRetry: () => ref.invalidate(saleCandidatesProvider),
            ),
            data: (items) {
              final active = items.where((p) => p.status.isLive).toList();
              if (active.isEmpty) {
                return Text(
                  l10n.liveNoListings,
                  style: context.dsText.caption.tint(c.onSurfaceVariant),
                );
              }
              return Column(
                children: [
                  for (final product in active)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _picked.contains(product.id),
                      onChanged: (_) => _toggle(product),
                      secondary: LiveThumb(
                        url: product.media.firstOrNull?.displayUrl,
                        size: DsSizes.thumbSm,
                      ),
                      title: Text(
                        product.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.dsText.labelStrong.tint(c.onSurface),
                      ),
                      subtitle: Text(
                        product.price.format(),
                        style: context.dsText.caption.tint(c.onSurfaceVariant),
                      ),
                    ),
                ],
              );
            },
          ),
          DsGaps.vXl,
          PrimaryButton(
            label: _scheduledAt == null
                ? l10n.liveCreateNow
                : l10n.liveCreateLater,
            icon: Icons.videocam_rounded,
            isLoading: _saving,
            onPressed: _create,
          ),
          DsGaps.vXl,
        ],
      ),
    );
  }
}
