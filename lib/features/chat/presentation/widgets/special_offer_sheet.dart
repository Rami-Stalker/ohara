import 'package:flutter/material.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';

/// What the boutique chose for a «عرض خاص».
typedef SpecialOfferChoice = ({int percent, int hours});

/// «عرض خاص للزبونة» — how much off, and for how long. Fixed steps rather
/// than a free number: a private discount is a gesture, and these are the
/// ones shops actually make.
abstract final class SpecialOfferSheet {
  static const percents = [10, 15, 20, 25, 30];
  static const validities = [24, 72, 168];

  static Future<SpecialOfferChoice?> show(BuildContext context) {
    final l10n = context.l10n;
    return DsBottomSheet.showTitled<SpecialOfferChoice>(
      context,
      title: l10n.chatOfferSheetTitle,
      subtitle: l10n.chatOfferSheetHint,
      child: const _OfferForm(),
    );
  }
}

class _OfferForm extends StatefulWidget {
  const _OfferForm();

  @override
  State<_OfferForm> createState() => _OfferFormState();
}

class _OfferFormState extends State<_OfferForm> {
  int _percent = 15;
  int _hours = 24;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    String validity(int hours) => switch (hours) {
      24 => l10n.chatOfferValidityDay,
      72 => l10n.chatOfferValidity3Days,
      _ => l10n.chatOfferValidityWeek,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(l10n.chatOfferDiscountLabel, style: context.dsText.labelStrong),
        DsGaps.vSm,
        Wrap(
          spacing: DsSpacing.sm,
          runSpacing: DsSpacing.sm,
          children: [
            for (final percent in SpecialOfferSheet.percents)
              DsChip(
                label: l10n.chatOfferDiscount(percent),
                selected: percent == _percent,
                onTap: () => setState(() => _percent = percent),
              ),
          ],
        ),
        DsGaps.vLg,
        Text(l10n.chatOfferValidityLabel, style: context.dsText.labelStrong),
        DsGaps.vSm,
        Wrap(
          spacing: DsSpacing.sm,
          runSpacing: DsSpacing.sm,
          children: [
            for (final hours in SpecialOfferSheet.validities)
              DsChip(
                label: validity(hours),
                selected: hours == _hours,
                onTap: () => setState(() => _hours = hours),
              ),
          ],
        ),
        DsGaps.vXl,
        DsButton(
          label: l10n.chatOfferSend,
          icon: Icons.local_offer_rounded,
          onPressed: () => Navigator.of(
            context,
          ).pop<SpecialOfferChoice>((percent: _percent, hours: _hours)),
        ),
      ],
    );
  }
}
