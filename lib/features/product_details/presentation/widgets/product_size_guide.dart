import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/features/catalog/domain/entities/size_chart.dart';
import 'package:ohara/features/catalog/presentation/providers/categories_provider.dart';

/// «دليل المقاسات» under the size picker.
///
/// The charts have been in the catalogue since the taxonomy was built —
/// bust, waist and hips per size for clothing, foot length for shoes — and
/// nothing on the product page showed them. Renders nothing for a category
/// without one, or while it loads, so a lipstick's page reads as before.
class ProductSizeGuideLink extends ConsumerWidget {
  const ProductSizeGuideLink({super.key, required this.categoryId});

  final String categoryId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (categoryId.isEmpty) return const SizedBox.shrink();
    final arabic = context.l10n.localeName.startsWith('ar');
    final chart = ref
        .watch(sizeChartProvider((categoryId: categoryId, arabic: arabic)))
        .value;
    if (chart == null) return const SizedBox.shrink();

    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        onPressed: () => showSizeGuide(context, chart),
        icon: const Icon(Icons.straighten_rounded, size: DsSizes.iconSm),
        label: Text(context.l10n.sizeGuide),
      ),
    );
  }
}

Future<void> showSizeGuide(BuildContext context, SizeChart chart) {
  final l10n = context.l10n;
  return DsBottomSheet.showTitled(
    context,
    title: l10n.sizeGuide,
    subtitle: chart.title.isEmpty ? null : chart.title,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SizeTable(chart: chart),
        DsGaps.vMd,
        Text(
          l10n.sizeGuideNote,
          style: context.dsText.bodySmall.tint(
            context.dsColors.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );
}

class _SizeTable extends StatelessWidget {
  const _SizeTable({required this.chart});

  final SizeChart chart;

  @override
  Widget build(BuildContext context) {
    final colors = context.dsColors;
    final width = chart.columns.length;

    Widget cell(String text, {bool header = false, bool first = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: DsSpacing.xs,
            vertical: DsSpacing.sm,
          ),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: header || first
                ? context.dsText.bodySmall.semibold.tint(colors.onSurface)
                : context.dsText.bodySmall.tint(colors.onSurfaceVariant),
          ),
        );

    return ClipRRect(
      borderRadius: DsRadius.borderMd,
      child: Table(
        border: TableBorder.symmetric(
          inside: BorderSide(color: colors.divider),
        ),
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(
            decoration: BoxDecoration(color: colors.surfaceVariant),
            children: [
              for (final column in chart.columns) cell(column, header: true),
            ],
          ),
          for (final row in chart.rows)
            TableRow(
              children: [
                // Padded or trimmed to the headings, so a short row cannot
                // break the table and a long one cannot widen it.
                for (var i = 0; i < width; i++)
                  cell(i < row.length ? row[i] : '', first: i == 0),
              ],
            ),
        ],
      ),
    );
  }
}
