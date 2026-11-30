import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/features/rentals/domain/entities/rental.dart';
import 'package:ohara/features/salons/presentation/widgets/salon_labels.dart';
import 'package:ohara/l10n/app_localizations.dart';

/// The words «تأجير الفساتين والأزياء» is drawn in, in one place.
abstract final class RentalLabels {
  static String category(AppLocalizations l10n, RentalCategory value) =>
      switch (value) {
        RentalCategory.weddingDress => l10n.rentalCategoryWeddingDress,
        RentalCategory.eveningDress => l10n.rentalCategoryEveningDress,
        RentalCategory.engagementDress => l10n.rentalCategoryEngagementDress,
        RentalCategory.traditional => l10n.rentalCategoryTraditional,
        RentalCategory.abaya => l10n.rentalCategoryAbaya,
        RentalCategory.kids => l10n.rentalCategoryKids,
        RentalCategory.accessories => l10n.rentalCategoryAccessories,
        RentalCategory.jewelry => l10n.rentalCategoryJewelry,
        RentalCategory.bags => l10n.rentalCategoryBags,
        RentalCategory.shoes => l10n.rentalCategoryShoes,
        RentalCategory.other => l10n.rentalCategoryOther,
      };

  static String status(AppLocalizations l10n, RentalBookingStatus value) =>
      switch (value) {
        RentalBookingStatus.requested => l10n.rentalStatusRequested,
        RentalBookingStatus.confirmed => l10n.rentalStatusConfirmed,
        RentalBookingStatus.pickedUp => l10n.rentalStatusPickedUp,
        RentalBookingStatus.returned => l10n.rentalStatusReturned,
        RentalBookingStatus.completed => l10n.rentalStatusCompleted,
        RentalBookingStatus.cancelled => l10n.rentalStatusCancelled,
        RentalBookingStatus.declined => l10n.rentalStatusDeclined,
        RentalBookingStatus.noShow => l10n.rentalStatusNoShow,
      };

  /// One sentence on what happens next, for her.
  static String hint(AppLocalizations l10n, RentalBooking booking) {
    if (booking.isOverdue) return l10n.rentalHintOverdue;
    return switch (booking.status) {
      RentalBookingStatus.requested => l10n.rentalHintRequested,
      RentalBookingStatus.confirmed => l10n.rentalHintConfirmed,
      RentalBookingStatus.pickedUp => l10n.rentalHintPickedUp(
        date(l10n, booking.endDate),
      ),
      RentalBookingStatus.returned => l10n.rentalHintReturned,
      RentalBookingStatus.completed => l10n.rentalHintCompleted,
      RentalBookingStatus.cancelled =>
        booking.cancelledBy == 'SYSTEM'
            ? l10n.rentalHintExpired
            : l10n.rentalHintCancelled,
      RentalBookingStatus.declined => l10n.rentalHintDeclined,
      RentalBookingStatus.noShow => l10n.rentalHintNoShow,
    };
  }

  static DsBadgeTone tone(RentalBooking booking) {
    if (booking.isOverdue) return DsBadgeTone.sale;
    return switch (booking.status) {
      RentalBookingStatus.requested => DsBadgeTone.warning,
      RentalBookingStatus.confirmed => DsBadgeTone.info,
      RentalBookingStatus.pickedUp => DsBadgeTone.primary,
      RentalBookingStatus.returned => DsBadgeTone.accent,
      RentalBookingStatus.completed => DsBadgeTone.success,
      RentalBookingStatus.cancelled ||
      RentalBookingStatus.declined ||
      RentalBookingStatus.noShow => DsBadgeTone.neutral,
    };
  }

  static String fit(AppLocalizations l10n, String value) => switch (value) {
    'small' => l10n.rentalFitSmall,
    'large' => l10n.rentalFitLarge,
    _ => l10n.rentalFitTrue,
  };

  /// `2026-12-24` → «الخميس 24 كانون الأول», reusing the salon calendar's words.
  static String date(AppLocalizations l10n, String value) {
    final parsed = parse(value);
    return parsed == null ? value : SalonLabels.date(l10n, parsed);
  }

  /// «الخميس 24 ← السبت 26 كانون الأول», or one date when it is one day.
  static String range(AppLocalizations l10n, String start, String end) =>
      start == end
      ? date(l10n, start)
      : '${date(l10n, start)} ← ${date(l10n, end)}';

  /// A local date as a wall-calendar `DateTime` with no time zone in it.
  static DateTime? parse(String value) {
    final parts = value.split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    return DateTime(y, m, d);
  }

  static String format(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  static String weekday(AppLocalizations l10n, int weekday) =>
      SalonLabels.weekday(l10n, weekday);
}
