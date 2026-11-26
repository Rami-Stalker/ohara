import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart' hide TextDirection;

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/utils/arabic_numerals.dart';
import 'package:ohara/features/installments/domain/entities/installment.dart';
import 'package:ohara/l10n/app_localizations.dart';

/// Words and tones for «قسّطيها», in one place so the card, the detail page and
/// the checkout never disagree about what a status is called.
abstract final class InstallmentLabels {
  static String date(BuildContext context, DateTime value) {
    final locale = Localizations.localeOf(context).languageCode;
    return toWesternDigits(DateFormat.yMMMd(locale).format(value));
  }

  static String planStatus(AppLocalizations l10n, InstallmentPlanStatus status) =>
      switch (status) {
        InstallmentPlanStatus.awaitingDownPayment => l10n.installmentPlanAwaiting,
        InstallmentPlanStatus.active => l10n.installmentPlanActive,
        InstallmentPlanStatus.completed => l10n.installmentPlanCompleted,
        InstallmentPlanStatus.defaulted => l10n.installmentPlanDefaulted,
        InstallmentPlanStatus.cancelled => l10n.installmentPlanCancelled,
      };

  static DsBadgeTone planTone(InstallmentPlan plan) {
    if (plan.hasOverdue || plan.status == InstallmentPlanStatus.defaulted) {
      return DsBadgeTone.sale;
    }
    return switch (plan.status) {
      InstallmentPlanStatus.completed => DsBadgeTone.success,
      InstallmentPlanStatus.cancelled => DsBadgeTone.neutral,
      InstallmentPlanStatus.awaitingDownPayment => DsBadgeTone.warning,
      _ => DsBadgeTone.primary,
    };
  }

  static String status(AppLocalizations l10n, Installment row) {
    if (row.overdue) return l10n.installmentStatusOverdue;
    return switch (row.status) {
      InstallmentStatus.due => l10n.installmentStatusDue,
      InstallmentStatus.submitted => l10n.installmentStatusSubmitted,
      InstallmentStatus.paid => l10n.installmentStatusPaid,
      InstallmentStatus.waived => l10n.installmentStatusWaived,
    };
  }

  static DsBadgeTone tone(Installment row) {
    if (row.overdue) return DsBadgeTone.sale;
    return switch (row.status) {
      InstallmentStatus.due => DsBadgeTone.primary,
      InstallmentStatus.submitted => DsBadgeTone.info,
      InstallmentStatus.paid => DsBadgeTone.success,
      InstallmentStatus.waived => DsBadgeTone.neutral,
    };
  }
}
