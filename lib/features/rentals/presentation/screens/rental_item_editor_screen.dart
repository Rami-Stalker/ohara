import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/errors/app_exception.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/media/media_asset.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/features/rentals/data/datasources/rentals_remote_datasource.dart';
import 'package:ohara/features/rentals/domain/entities/rental.dart';
import 'package:ohara/features/rentals/presentation/providers/rentals_providers.dart';
import 'package:ohara/features/rentals/presentation/widgets/rental_labels.dart';

/// Adding or editing one piece: its photographs, its words, its prices, and
/// its size grid — each size with how many the shop owns and, optionally, the
/// tape-measure numbers that make a size label mean something.
///
/// Sizes are edited as a whole grid and saved in one request; the server
/// refuses to shrink a size below what is already promised for some future
/// day, and that refusal is shown here in its own words.
class RentalItemEditorScreen extends ConsumerWidget {
  const RentalItemEditorScreen({super.key, this.itemId});

  final String? itemId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    if (itemId == null) return const _Editor(item: null);
    final items = ref.watch(myRentalItemsProvider);
    return items.when(
      loading: () => Scaffold(
        appBar: OharaAppBar(title: l10n.rentalEditPiece),
        body: const Center(child: DsLoadingIndicator()),
      ),
      error: (_, _) => Scaffold(
        appBar: OharaAppBar(title: l10n.rentalEditPiece),
        body: DsErrorState(
          message: l10n.rentalWorkspaceLoadError,
          onRetry: () => ref.invalidate(myRentalItemsProvider),
        ),
      ),
      data: (list) =>
          _Editor(item: list.where((i) => i.id == itemId).firstOrNull),
    );
  }
}

class _SizeRow {
  _SizeRow({
    this.id,
    String size = '',
    int quantity = 1,
    int? bust,
    int? waist,
    int? hips,
    int? length,
  }) : size = TextEditingController(text: size),
       quantity = TextEditingController(text: '$quantity'),
       bust = TextEditingController(text: bust?.toString() ?? ''),
       waist = TextEditingController(text: waist?.toString() ?? ''),
       hips = TextEditingController(text: hips?.toString() ?? ''),
       length = TextEditingController(text: length?.toString() ?? '');

  final String? id;
  final TextEditingController size;
  final TextEditingController quantity;
  final TextEditingController bust;
  final TextEditingController waist;
  final TextEditingController hips;
  final TextEditingController length;

  void dispose() {
    for (final c in [size, quantity, bust, waist, hips, length]) {
      c.dispose();
    }
  }

  RentalVariantDraft? toDraft() {
    final label = size.text.trim();
    if (label.isEmpty) return null;
    int? n(TextEditingController c) => int.tryParse(c.text.trim());
    return RentalVariantDraft(
      id: id,
      size: label,
      quantity: n(quantity) ?? 1,
      bustCm: n(bust),
      waistCm: n(waist),
      hipsCm: n(hips),
      lengthCm: n(length),
    );
  }
}

class _Editor extends ConsumerStatefulWidget {
  const _Editor({required this.item});

  final RentalItem? item;

  @override
  ConsumerState<_Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<_Editor> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.item?.title);
  late final _description = TextEditingController(
    text: widget.item?.description,
  );
  late final _color = TextEditingController(text: widget.item?.color);
  late final _designer = TextEditingController(text: widget.item?.designer);
  late final _material = TextEditingController(text: widget.item?.material);
  late final _includes = TextEditingController(text: widget.item?.includes);
  late final _price = TextEditingController(
    text: _num(widget.item?.price.approximateValue),
  );
  late final _period = TextEditingController(
    text: '${widget.item?.basePeriodDays ?? 3}',
  );
  late final _extra = TextEditingController(
    text: _num(widget.item?.extraDayPrice?.approximateValue),
  );
  late final _deposit = TextEditingController(
    text: _num(widget.item?.deposit.approximateValue),
  );
  late final _lateFee = TextEditingController(
    text: _num(widget.item?.lateFeePerDay?.approximateValue),
  );
  late final _retail = TextEditingController(
    text: _num(widget.item?.retailValue?.approximateValue),
  );
  late final _sizeNotes = TextEditingController(text: widget.item?.sizeNotes);
  late final _care = TextEditingController(text: widget.item?.careNotes);
  late RentalCategory _category =
      widget.item?.category ?? RentalCategory.eveningDress;
  late bool _active = widget.item?.isActive ?? true;
  late List<String> _media = [
    for (final m in widget.item?.media ?? const <RentalMedia>[]) m.url,
  ];
  late final List<_SizeRow> _sizes = widget.item == null
      ? [_SizeRow()]
      : [
          for (final v in widget.item!.variants.where((v) => v.isActive))
            _SizeRow(
              id: v.id,
              size: v.size,
              quantity: v.quantity,
              bust: v.bustCm,
              waist: v.waistCm,
              hips: v.hipsCm,
              length: v.lengthCm,
            ),
        ];
  bool _uploading = false;
  bool _saving = false;

  static String _num(double? value) => value == null || value == 0
      ? ''
      : (value == value.roundToDouble() ? value.toInt().toString() : '$value');

  @override
  void dispose() {
    for (final c in [
      _title,
      _description,
      _color,
      _designer,
      _material,
      _includes,
      _price,
      _period,
      _extra,
      _deposit,
      _lateFee,
      _retail,
      _sizeNotes,
      _care,
    ]) {
      c.dispose();
    }
    for (final row in _sizes) {
      row.dispose();
    }
    super.dispose();
  }

  num? _money(TextEditingController c) =>
      num.tryParse(c.text.trim().replaceAll(',', ''));

  Future<void> _save() async {
    final l10n = context.l10n;
    if (!(_form.currentState?.validate() ?? false)) return;
    final variants = _sizes
        .map((row) => row.toDraft())
        .whereType<RentalVariantDraft>()
        .toList();
    if (variants.isEmpty) {
      DsSnackbar.error(context, l10n.rentalAddOneSize);
      return;
    }
    setState(() => _saving = true);
    try {
      await ref
          .read(rentalActionsProvider)
          .saveItem(
            widget.item?.id,
            RentalItemDraft(
              title: _title.text.trim(),
              category: _category,
              price: _money(_price) ?? 0,
              variants: variants,
              description: _description.text.trim(),
              color: _color.text.trim(),
              designer: _designer.text.trim(),
              material: _material.text.trim(),
              includes: _includes.text.trim(),
              basePeriodDays: int.tryParse(_period.text.trim()) ?? 3,
              extraDayPrice: _money(_extra),
              deposit: _money(_deposit) ?? 0,
              lateFeePerDay: _money(_lateFee),
              retailValue: _money(_retail),
              sizeNotes: _sizeNotes.text.trim(),
              careNotes: _care.text.trim(),
              isActive: _active,
              mediaUrls: _media,
            ),
          );
      if (!mounted) return;
      DsSnackbar.success(context, l10n.rentalSaved);
      context.pop();
    } on AppException catch (error) {
      if (!mounted) return;
      DsSnackbar.error(
        context,
        error.message.isNotEmpty ? error.message : l10n.rentalActionFailed,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _hide() async {
    final l10n = context.l10n;
    final ok = await DsDialog.confirm(
      context,
      title: l10n.rentalHidePieceTitle,
      message: l10n.rentalHidePieceBody,
      confirmLabel: l10n.rentalHidePiece,
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(rentalActionsProvider).deactivateItem(widget.item!.id);
      if (!mounted) return;
      context.pop();
    } on AppException catch (error) {
      if (!mounted) return;
      DsSnackbar.error(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final money = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))];
    final digits = [FilteringTextInputFormatter.digitsOnly];
    String? required(String? value) =>
        (value ?? '').trim().isEmpty ? l10n.rentalRequired : null;

    return Scaffold(
      backgroundColor: c.background,
      appBar: OharaAppBar(
        title: widget.item == null ? l10n.rentalAddPiece : l10n.rentalEditPiece,
        actions: [
          if (widget.item != null)
            DsIconButton(
              icon: Icons.visibility_outlined,
              tooltip: l10n.rentalPreview,
              variant: DsIconButtonVariant.ghost,
              onPressed: () => unawaited(
                context.push(RoutePaths.rentalItemOf(widget.item!.id)),
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.all(DsSpacing.lg),
        child: DsButton(
          label: l10n.rentalSavePiece,
          isLoading: _saving,
          onPressed: _uploading || _saving ? null : () => unawaited(_save()),
        ),
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(DsSpacing.lg),
          children: [
            DsMediaField(
              label: l10n.rentalPhotos,
              helperText: l10n.rentalPhotosHelp,
              purpose: MediaPurpose.rental,
              maxItems: 8,
              initialUrls: _media,
              onChanged: (urls) => _media = urls,
              onUploadingChanged: (busy) => setState(() => _uploading = busy),
            ),
            DsGaps.vLg,
            DsInputField(
              controller: _title,
              label: l10n.rentalFieldTitle,
              validator: required,
              maxLength: 140,
            ),
            DsGaps.vSm,
            Text(
              l10n.rentalFieldCategory,
              style: context.dsText.labelLarge.tint(c.onSurface),
            ),
            DsGaps.vXs,
            Wrap(
              spacing: DsSpacing.xs,
              runSpacing: DsSpacing.xs,
              children: [
                for (final category in RentalCategory.values)
                  DsChip(
                    label: RentalLabels.category(l10n, category),
                    selected: _category == category,
                    onTap: () => setState(() => _category = category),
                  ),
              ],
            ),
            DsGaps.vMd,
            Row(
              children: [
                Expanded(
                  child: DsInputField(
                    controller: _color,
                    label: l10n.rentalFieldColor,
                  ),
                ),
                const SizedBox(width: DsSpacing.sm),
                Expanded(
                  child: DsInputField(
                    controller: _designer,
                    label: l10n.rentalFieldDesigner,
                  ),
                ),
              ],
            ),
            DsGaps.vSm,
            DsInputField(
              controller: _description,
              label: l10n.rentalFieldDescription,
              maxLines: 4,
              maxLength: 3000,
            ),
            DsGaps.vLg,
            Text(
              l10n.rentalPricing,
              style: context.dsText.cardTitle.tint(c.onSurface),
            ),
            DsGaps.vSm,
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: DsInputField(
                    controller: _price,
                    label: l10n.rentalFieldPrice,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: money,
                    validator: required,
                  ),
                ),
                const SizedBox(width: DsSpacing.sm),
                Expanded(
                  flex: 2,
                  child: DsInputField(
                    controller: _period,
                    label: l10n.rentalFieldPeriod,
                    keyboardType: TextInputType.number,
                    inputFormatters: digits,
                    validator: required,
                  ),
                ),
              ],
            ),
            DsGaps.vSm,
            DsInputField(
              controller: _extra,
              label: l10n.rentalFieldExtraDay,
              helperText: l10n.rentalFieldExtraDayHelp,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: money,
            ),
            DsGaps.vSm,
            Row(
              children: [
                Expanded(
                  child: DsInputField(
                    controller: _deposit,
                    label: l10n.rentalFieldDeposit,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: money,
                  ),
                ),
                const SizedBox(width: DsSpacing.sm),
                Expanded(
                  child: DsInputField(
                    controller: _lateFee,
                    label: l10n.rentalFieldLateFee,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: money,
                  ),
                ),
              ],
            ),
            DsGaps.vSm,
            DsInputField(
              controller: _retail,
              label: l10n.rentalFieldRetail,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: money,
            ),
            DsGaps.vLg,
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.rentalSizes,
                    style: context.dsText.cardTitle.tint(c.onSurface),
                  ),
                ),
                DsButton(
                  label: l10n.rentalAddSize,
                  icon: Icons.add_rounded,
                  size: DsButtonSize.sm,
                  isExpanded: false,
                  variant: DsButtonVariant.ghost,
                  onPressed: () => setState(() => _sizes.add(_SizeRow())),
                ),
              ],
            ),
            Text(
              l10n.rentalSizesHelp,
              style: context.dsText.caption.tint(c.onSurfaceVariant),
            ),
            DsGaps.vSm,
            for (var i = 0; i < _sizes.length; i += 1) ...[
              _SizeEditor(
                row: _sizes[i],
                onRemove: _sizes.length == 1
                    ? null
                    : () => setState(() {
                        _sizes.removeAt(i).dispose();
                      }),
              ),
              DsGaps.vSm,
            ],
            DsInputField(
              controller: _sizeNotes,
              label: l10n.rentalFieldSizeNotes,
              maxLength: 500,
            ),
            DsGaps.vLg,
            DsInputField(
              controller: _includes,
              label: l10n.rentalFieldIncludes,
              maxLength: 500,
            ),
            DsGaps.vSm,
            DsInputField(
              controller: _material,
              label: l10n.rentalFieldMaterial,
            ),
            DsGaps.vSm,
            DsInputField(
              controller: _care,
              label: l10n.rentalFieldCare,
              maxLength: 500,
            ),
            DsGaps.vMd,
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _active,
              onChanged: (value) => setState(() => _active = value),
              title: Text(l10n.rentalFieldActive),
              subtitle: Text(l10n.rentalFieldActiveHelp),
            ),
            if (widget.item != null) ...[
              DsGaps.vSm,
              DsButton(
                label: l10n.rentalHidePiece,
                icon: Icons.visibility_off_outlined,
                variant: DsButtonVariant.ghost,
                onPressed: () => unawaited(_hide()),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SizeEditor extends StatelessWidget {
  const _SizeEditor({required this.row, this.onRemove});

  final _SizeRow row;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final digits = [FilteringTextInputFormatter.digitsOnly];
    Widget cm(TextEditingController controller, String label) => Expanded(
      child: DsInputField(
        controller: controller,
        label: label,
        keyboardType: TextInputType.number,
        inputFormatters: digits,
      ),
    );
    return SurfaceCard(
      padding: const EdgeInsets.all(DsSpacing.sm),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                flex: 2,
                child: DsInputField(
                  controller: row.size,
                  label: l10n.rentalFieldSize,
                  maxLength: 24,
                ),
              ),
              const SizedBox(width: DsSpacing.sm),
              Expanded(
                child: DsInputField(
                  controller: row.quantity,
                  label: l10n.rentalFieldQuantity,
                  keyboardType: TextInputType.number,
                  inputFormatters: digits,
                ),
              ),
              if (onRemove != null)
                DsIconButton(
                  icon: Icons.delete_outline_rounded,
                  tooltip: l10n.rentalRemoveSize,
                  variant: DsIconButtonVariant.ghost,
                  onPressed: onRemove,
                ),
            ],
          ),
          DsGaps.vXs,
          Row(
            children: [
              cm(row.bust, l10n.rentalFieldBust),
              const SizedBox(width: DsSpacing.xs),
              cm(row.waist, l10n.rentalFieldWaist),
              const SizedBox(width: DsSpacing.xs),
              cm(row.hips, l10n.rentalFieldHips),
              const SizedBox(width: DsSpacing.xs),
              cm(row.length, l10n.rentalFieldLength),
            ],
          ),
        ],
      ),
    );
  }
}
