import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/features/seller_intelligence/domain/entities/intelligence.dart';
import 'package:ohara/l10n/app_localizations.dart';

/// The words and the colour for a health band — one vocabulary for every
/// place the seller app grades her shop.
///
/// The server sends its own Arabic `band_label`, but only the health page
/// used it; the dashboard gauge said «ممتاز» and, for a while, «Excellent».
/// Naming the band here means the gauge, the header chip, the intelligence
/// card and the health page cannot drift apart, and an English reader gets
/// English.
extension HealthBandLabel on HealthBand {
  String labelOf(AppLocalizations l10n) => switch (this) {
    HealthBand.exemplary => l10n.healthBandExemplary,
    HealthBand.strong => l10n.healthBandStrong,
    HealthBand.steady => l10n.healthBandSteady,
    HealthBand.atRisk => l10n.healthBandAtRisk,
    HealthBand.building => l10n.healthBandBuilding,
  };

  DsTone get tone => switch (this) {
    HealthBand.exemplary || HealthBand.strong => DsTone.positive,
    HealthBand.steady => DsTone.info,
    HealthBand.atRisk => DsTone.caution,
    HealthBand.building => DsTone.neutral,
  };
}
