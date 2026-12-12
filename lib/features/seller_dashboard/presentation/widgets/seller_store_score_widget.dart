import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/features/seller_dashboard/presentation/providers/seller_dashboard_provider.dart';
import 'package:ohara/features/seller_dashboard/presentation/providers/store_health_provider.dart';
import 'package:ohara/features/seller_intelligence/presentation/widgets/health_band_labels.dart';

/// Her shop's health as a gauge and its three working parts.
///
/// Reads [storeHealthProvider], so it shows the same number, in the same
/// words, as the header chip, the intelligence card and the health page —
/// and opens that page, where the number is explained.
class SellerStoreScoreWidget extends ConsumerWidget {
  const SellerStoreScoreWidget({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loading = ref.watch(
      sellerDashboardNotifierProvider.select((s) => s.isInitialLoading),
    );
    final health = ref.watch(storeHealthProvider);
    final c = context.dsColors;
    final l10n = context.l10n;

    if (loading && health == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: DsSpacing.lg),
        child: DsShimmer(
          child: DsSkeleton.box(height: 180, borderRadius: DsRadius.xxl),
        ),
      );
    }
    if (health == null) return const SizedBox.shrink();

    final band = health.band.labelOf(l10n);
    return Padding(
          padding: const EdgeInsets.symmetric(horizontal: DsSpacing.lg),
          child: DsScaleAnimations.tapScale(
            onTap: () => context.push(RoutePaths.sellerHealth),
            pressedScale: 0.98,
            semanticLabel: l10n.healthChipSemantics(health.score, band),
            child: Container(
              padding: const EdgeInsets.all(DsSpacing.lg),
              decoration: BoxDecoration(
                color: c.card,
                borderRadius: DsRadius.borderXxl,
                border: Border.all(color: c.border.withValues(alpha: 0.5)),
                boxShadow: context.softShadow,
              ),
              child: Row(
                children: [
                  _ScoreGauge(health: health),
                  const SizedBox(width: DsSpacing.lg),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                context.l10n.sellerStorePerformance,
                                style: context.dsText.tileTitle.copyWith(
                                  fontWeight: DsTypography.bold,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: DsSizes.iconSm,
                              color: c.onSurfaceVariant,
                            ),
                          ],
                        ),
                        Text(
                          band,
                          style: context.dsText.caption.tint(
                            context.toneColor(health.band.tone),
                          ),
                        ),
                        const SizedBox(height: DsSpacing.xs),
                        _ScoreBar(
                          label: context.l10n.sellerFulfillment,
                          value: health.fulfillment,
                          color: c.success,
                        ),
                        const SizedBox(height: DsSpacing.xs),
                        _ScoreBar(
                          label: context.l10n.sellerResponsiveness,
                          value: health.responsiveness,
                          color: c.info,
                        ),
                        const SizedBox(height: DsSpacing.xs),
                        _ScoreBar(
                          label: context.l10n.sellerProductQuality,
                          value: health.quality,
                          color: c.secondary,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        )
        .animate()
        .fadeIn(duration: 380.ms, curve: Curves.easeOut)
        .slideY(begin: 0.04, end: 0, duration: 380.ms);
  }
}

class _ScoreGauge extends StatefulWidget {
  const _ScoreGauge({required this.health});

  final StoreHealthView health;

  @override
  State<_ScoreGauge> createState() => _ScoreGaugeState();
}

class _ScoreGaugeState extends State<_ScoreGauge>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    _anim = CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic);
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final health = widget.health;
    final color = context.toneColor(health.band.tone);

    return AnimatedBuilder(
      animation: _anim,
      builder: (context, _) => CustomPaint(
        size: const Size(88, 88),
        painter: _GaugePainter(
          // A provisional shop gets an empty track rather than an arc that
          // reads as a verdict on a week of history.
          value: health.isProvisional ? 0 : health.score / 100 * _anim.value,
          color: color,
          trackColor: c.surfaceVariant,
        ),
        child: SizedBox(
          width: 88,
          height: 88,
          child: Center(
            child: Text(
              health.isProvisional
                  ? '—'
                  : '${(health.score * _anim.value).round()}',
              style: context.dsText.screenTitle.copyWith(
                fontWeight: DsTypography.bold,
                color: color,
                height: 1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  const _GaugePainter({
    required this.value,
    required this.color,
    required this.trackColor,
  });

  final double value;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 8.0;
    const startAngle = math.pi * 0.75;
    const sweepFull = math.pi * 1.5;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    // Track.
    canvas.drawArc(
      rect,
      startAngle,
      sweepFull,
      false,
      Paint()
        ..color = trackColor
        ..strokeWidth = strokeWidth
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );

    // Value arc.
    if (value > 0) {
      canvas.drawArc(
        rect,
        startAngle,
        sweepFull * value,
        false,
        Paint()
          ..color = color
          ..strokeWidth = strokeWidth
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_GaugePainter old) =>
      old.value != value || old.color != color;
}

class _ScoreBar extends StatelessWidget {
  const _ScoreBar({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;

  /// Null means unmeasured, which is drawn as an empty track and a dash
  /// rather than as a score of zero.
  final int? value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;

    return Row(
      children: [
        SizedBox(
          width: 100,
          child: Text(
            label,
            style: context.dsText.caption.copyWith(
              color: c.onSurfaceVariant,
              fontSize: DsTypography.labelMicro,
            ),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: DsRadius.borderFull,
            child: Stack(
              children: [
                Container(height: 5, color: c.surfaceVariant),
                FractionallySizedBox(
                  widthFactor: (value ?? 0) / 100,
                  child: Container(
                    height: 5,
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: DsRadius.borderFull,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: DsSpacing.xs),
        SizedBox(
          width: 28,
          child: Text(
            value == null ? '—' : '$value',
            textAlign: TextAlign.end,
            style: context.dsText.caption.copyWith(
              fontWeight: DsTypography.bold,
              color: color,
              fontSize: DsTypography.labelMicro,
            ),
          ),
        ),
      ],
    );
  }
}
