import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/errors/app_exception.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/media/media_asset.dart';
import 'package:ohara/features/rentals/data/datasources/rentals_remote_datasource.dart';
import 'package:ohara/features/rentals/domain/entities/rental.dart';
import 'package:ohara/features/rentals/presentation/providers/rentals_providers.dart';
import 'package:ohara/features/rentals/presentation/widgets/rental_labels.dart';

/// The shop's own details and rules: who it is, where, its photographs, the
/// counter's days and hours, how long and how far ahead it lends, the
/// cleaning days, cancellation, delivery, alterations, and its terms in its
/// own words. Days it is shut are managed at the bottom.
class RentalShopEditorScreen extends ConsumerWidget {
  const RentalShopEditorScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final async = ref.watch(myRentalShopProvider);
    return async.when(
      loading: () => Scaffold(
        appBar: OharaAppBar(title: l10n.rentalEditShop),
        body: const Center(child: DsLoadingIndicator()),
      ),
      error: (_, _) => Scaffold(
        appBar: OharaAppBar(title: l10n.rentalEditShop),
        body: DsErrorState(
          message: l10n.rentalWorkspaceLoadError,
          onRetry: () => ref.invalidate(myRentalShopProvider),
        ),
      ),
      data: (shop) => _Editor(shop: shop),
    );
  }
}

class _Editor extends ConsumerStatefulWidget {
  const _Editor({required this.shop});

  final RentalShop? shop;

  @override
  ConsumerState<_Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<_Editor> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.shop?.name);
  late final _tagline = TextEditingController(text: widget.shop?.tagline);
  late final _about = TextEditingController(text: widget.shop?.about);
  late final _governorate = TextEditingController(
    text: widget.shop?.governorate,
  );
  late final _city = TextEditingController(text: widget.shop?.city);
  late final _district = TextEditingController(text: widget.shop?.district);
  late final _address = TextEditingController(text: widget.shop?.addressLine);
  late final _landmark = TextEditingController(text: widget.shop?.landmark);
  late final _phone = TextEditingController(text: widget.shop?.phone);
  late final _whatsapp = TextEditingController(text: widget.shop?.whatsapp);
  late final _opens = TextEditingController(
    text: widget.shop?.opensAt ?? '10:00',
  );
  late final _closes = TextEditingController(
    text: widget.shop?.closesAt ?? '21:00',
  );
  late final _lead = TextEditingController(
    text: '${widget.shop?.leadDays ?? 1}',
  );
  late final _min = TextEditingController(
    text: '${widget.shop?.minRentalDays ?? 1}',
  );
  late final _max = TextEditingController(
    text: '${widget.shop?.maxRentalDays ?? 7}',
  );
  late final _buffer = TextEditingController(
    text: '${widget.shop?.cleaningBufferDays ?? 1}',
  );
  late final _cancel = TextEditingController(
    text: '${widget.shop?.cancellationHours ?? 48}',
  );
  late final _deliveryFee = TextEditingController(
    text: widget.shop?.deliveryFee == null
        ? ''
        : '${widget.shop!.deliveryFee!.approximateValue.toInt()}',
  );
  late final _terms = TextEditingController(text: widget.shop?.rentalTerms);
  late Set<int> _closed = {...?widget.shop?.closedWeekdays};
  late bool _instant = widget.shop?.instantBooking ?? false;
  late bool _delivers = widget.shop?.delivers ?? false;
  late bool _alterations = widget.shop?.offersAlterations ?? false;
  late List<String> _logo = [
    if (widget.shop?.logoUrl != null) widget.shop!.logoUrl!,
  ];
  late List<String> _cover = [
    if (widget.shop?.coverUrl != null) widget.shop!.coverUrl!,
  ];
  late List<String> _gallery = [
    for (final m in widget.shop?.media ?? const <RentalMedia>[]) m.url,
  ];
  int _uploading = 0;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.shop == null) _closed = {5};
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _tagline,
      _about,
      _governorate,
      _city,
      _district,
      _address,
      _landmark,
      _phone,
      _whatsapp,
      _opens,
      _closes,
      _lead,
      _min,
      _max,
      _buffer,
      _cancel,
      _deliveryFee,
      _terms,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _busy(bool value) => setState(() => _uploading += value ? 1 : -1);

  String? _nonEmpty(TextEditingController c) =>
      c.text.trim().isEmpty ? null : c.text.trim();

  Future<void> _save() async {
    final l10n = context.l10n;
    if (!(_form.currentState?.validate() ?? false)) return;
    final min = int.tryParse(_min.text) ?? 1;
    final max = int.tryParse(_max.text) ?? 7;
    if (min > max) {
      DsSnackbar.error(context, l10n.rentalMinOverMax);
      return;
    }
    setState(() => _saving = true);
    final actions = ref.read(rentalActionsProvider);
    try {
      await actions.saveShop(
        RentalShopDraft(
          name: _name.text.trim(),
          governorate: _governorate.text.trim(),
          city: _city.text.trim(),
          addressLine: _address.text.trim(),
          tagline: _tagline.text.trim(),
          about: _about.text.trim(),
          district: _nonEmpty(_district),
          landmark: _nonEmpty(_landmark),
          phone: _nonEmpty(_phone),
          whatsapp: _nonEmpty(_whatsapp),
          logoUrl: _logo.firstOrNull ?? '',
          coverUrl: _cover.firstOrNull ?? '',
          closedWeekdays: _closed.toList()..sort(),
          opensAt: _opens.text.trim(),
          closesAt: _closes.text.trim(),
          leadDays: int.tryParse(_lead.text),
          minRentalDays: min,
          maxRentalDays: max,
          cleaningBufferDays: int.tryParse(_buffer.text),
          cancellationHours: int.tryParse(_cancel.text),
          instantBooking: _instant,
          delivers: _delivers,
          deliveryFee: _delivers
              ? num.tryParse(_deliveryFee.text.trim())
              : null,
          offersAlterations: _alterations,
          rentalTerms: _terms.text.trim(),
        ),
      );
      await actions.setShopMedia(_gallery);
      if (!mounted) return;
      DsSnackbar.success(context, l10n.rentalSaved);
      if (context.canPop()) context.pop();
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

  Future<void> _addClosure() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    try {
      await ref
          .read(rentalActionsProvider)
          .addClosure(RentalLabels.format(picked));
    } on AppException catch (error) {
      if (mounted) DsSnackbar.error(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final digits = [FilteringTextInputFormatter.digitsOnly];
    String? required(String? v) =>
        (v ?? '').trim().length < 2 ? l10n.rentalRequired : null;
    String? time(String? v) =>
        RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch((v ?? '').trim())
        ? null
        : l10n.rentalTimeFormat;
    Widget number(
      TextEditingController controller,
      String label, {
      String? helper,
    }) => DsInputField(
      controller: controller,
      label: label,
      helperText: helper,
      keyboardType: TextInputType.number,
      inputFormatters: digits,
    );
    Widget section(String title) => Padding(
      padding: const EdgeInsets.only(top: DsSpacing.lg, bottom: DsSpacing.sm),
      child: Text(title, style: context.dsText.cardTitle.tint(c.onSurface)),
    );

    return Scaffold(
      backgroundColor: c.background,
      appBar: OharaAppBar(
        title: widget.shop == null ? l10n.rentalStart : l10n.rentalEditShop,
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.all(DsSpacing.lg),
        child: DsButton(
          label: l10n.rentalSaveShop,
          isLoading: _saving,
          onPressed: _uploading > 0 || _saving
              ? null
              : () => unawaited(_save()),
        ),
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(DsSpacing.lg),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: DsMediaField(
                    label: l10n.rentalLogo,
                    purpose: MediaPurpose.rental,
                    maxItems: 1,
                    initialUrls: _logo,
                    onChanged: (urls) => _logo = urls,
                    onUploadingChanged: _busy,
                  ),
                ),
                const SizedBox(width: DsSpacing.md),
                Expanded(
                  child: DsMediaField(
                    label: l10n.rentalCover,
                    purpose: MediaPurpose.rental,
                    maxItems: 1,
                    initialUrls: _cover,
                    onChanged: (urls) => _cover = urls,
                    onUploadingChanged: _busy,
                  ),
                ),
              ],
            ),
            DsGaps.vMd,
            DsMediaField(
              label: l10n.rentalGallery,
              helperText: l10n.rentalGalleryHelp,
              purpose: MediaPurpose.rental,
              maxItems: 12,
              initialUrls: _gallery,
              onChanged: (urls) => _gallery = urls,
              onUploadingChanged: _busy,
            ),
            section(l10n.rentalSectionAbout),
            DsInputField(
              controller: _name,
              label: l10n.rentalFieldShopName,
              validator: required,
              maxLength: 120,
            ),
            DsGaps.vSm,
            DsInputField(
              controller: _tagline,
              label: l10n.rentalFieldTagline,
              maxLength: 160,
            ),
            DsGaps.vSm,
            DsInputField(
              controller: _about,
              label: l10n.rentalFieldAbout,
              maxLines: 4,
              maxLength: 2000,
            ),
            section(l10n.rentalSectionWhere),
            Row(
              children: [
                Expanded(
                  child: DsInputField(
                    controller: _governorate,
                    label: l10n.rentalFieldGovernorate,
                    validator: required,
                  ),
                ),
                const SizedBox(width: DsSpacing.sm),
                Expanded(
                  child: DsInputField(
                    controller: _city,
                    label: l10n.rentalFieldCity,
                    validator: required,
                  ),
                ),
              ],
            ),
            DsGaps.vSm,
            DsInputField(
              controller: _district,
              label: l10n.rentalFieldDistrict,
            ),
            DsGaps.vSm,
            DsInputField(
              controller: _address,
              label: l10n.rentalFieldAddress,
              validator: (v) =>
                  (v ?? '').trim().length < 3 ? l10n.rentalRequired : null,
            ),
            DsGaps.vSm,
            DsInputField(
              controller: _landmark,
              label: l10n.rentalFieldLandmark,
            ),
            DsGaps.vSm,
            Row(
              children: [
                Expanded(
                  child: DsInputField(
                    controller: _phone,
                    label: l10n.rentalFieldPhone,
                    keyboardType: TextInputType.phone,
                  ),
                ),
                const SizedBox(width: DsSpacing.sm),
                Expanded(
                  child: DsInputField(
                    controller: _whatsapp,
                    label: l10n.rentalFieldWhatsapp,
                    keyboardType: TextInputType.phone,
                  ),
                ),
              ],
            ),
            section(l10n.rentalSectionCounter),
            Text(
              l10n.rentalClosedDays,
              style: context.dsText.labelLarge.tint(c.onSurface),
            ),
            DsGaps.vXs,
            Wrap(
              spacing: DsSpacing.xs,
              runSpacing: DsSpacing.xs,
              children: [
                for (final day in const [6, 0, 1, 2, 3, 4, 5])
                  DsChip(
                    label: RentalLabels.weekday(l10n, day),
                    selected: _closed.contains(day),
                    onTap: () => setState(() {
                      if (!_closed.remove(day) && _closed.length < 6) {
                        _closed.add(day);
                      }
                    }),
                  ),
              ],
            ),
            DsGaps.vSm,
            Row(
              children: [
                Expanded(
                  child: DsInputField(
                    controller: _opens,
                    label: l10n.rentalFieldOpens,
                    validator: time,
                  ),
                ),
                const SizedBox(width: DsSpacing.sm),
                Expanded(
                  child: DsInputField(
                    controller: _closes,
                    label: l10n.rentalFieldCloses,
                    validator: time,
                  ),
                ),
              ],
            ),
            section(l10n.rentalSectionRules),
            Row(
              children: [
                Expanded(child: number(_min, l10n.rentalFieldMinDays)),
                const SizedBox(width: DsSpacing.sm),
                Expanded(child: number(_max, l10n.rentalFieldMaxDays)),
              ],
            ),
            DsGaps.vSm,
            Row(
              children: [
                Expanded(child: number(_lead, l10n.rentalFieldLeadDays)),
                const SizedBox(width: DsSpacing.sm),
                Expanded(child: number(_buffer, l10n.rentalFieldBufferDays)),
              ],
            ),
            DsGaps.vSm,
            number(
              _cancel,
              l10n.rentalFieldCancelHours,
              helper: l10n.rentalFieldCancelHoursHelp,
            ),
            DsGaps.vSm,
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _instant,
              onChanged: (v) => setState(() => _instant = v),
              title: Text(l10n.rentalFieldInstant),
              subtitle: Text(l10n.rentalFieldInstantHelp),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _alterations,
              onChanged: (v) => setState(() => _alterations = v),
              title: Text(l10n.rentalAlterations),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _delivers,
              onChanged: (v) => setState(() => _delivers = v),
              title: Text(l10n.rentalDelivers),
            ),
            if (_delivers) number(_deliveryFee, l10n.rentalFieldDeliveryFee),
            DsGaps.vSm,
            DsInputField(
              controller: _terms,
              label: l10n.rentalTerms,
              hint: l10n.rentalTermsHint,
              maxLines: 5,
              maxLength: 4000,
            ),
            if (widget.shop != null) ...[
              section(l10n.rentalClosures),
              Text(
                l10n.rentalClosuresHelp,
                style: context.dsText.caption.tint(c.onSurfaceVariant),
              ),
              DsGaps.vXs,
              for (final closure in widget.shop!.closures)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event_busy_rounded),
                  title: Text(RentalLabels.date(l10n, closure.date)),
                  subtitle: closure.reason == null
                      ? null
                      : Text(closure.reason!),
                  trailing: DsIconButton(
                    icon: Icons.close_rounded,
                    tooltip: l10n.rentalRemoveClosure,
                    variant: DsIconButtonVariant.ghost,
                    onPressed: () => unawaited(
                      ref
                          .read(rentalActionsProvider)
                          .removeClosure(closure.date),
                    ),
                  ),
                ),
              DsButton(
                label: l10n.rentalAddClosure,
                icon: Icons.event_busy_outlined,
                variant: DsButtonVariant.tonal,
                onPressed: () => unawaited(_addClosure()),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
