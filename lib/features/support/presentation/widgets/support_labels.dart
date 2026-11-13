import 'package:material_ui/material_ui.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/features/support/domain/entities/support_ticket.dart';
import 'package:ohara/l10n/app_localizations.dart';

/// Every word «الدعم الفني» shows for a server enum, in one place.
extension SupportLabels on AppLocalizations {
  String supportStatusLabel(SupportTicketStatus status) => switch (status) {
    SupportTicketStatus.open => supportStatusOpen,
    SupportTicketStatus.pending => supportStatusPending,
    SupportTicketStatus.resolved => supportStatusResolved,
    SupportTicketStatus.closed => supportStatusClosed,
  };

  String supportCategoryLabel(SupportCategory category) => switch (category) {
    SupportCategory.order => supportCategoryOrder,
    SupportCategory.payment => supportCategoryPayment,
    SupportCategory.returns => supportCategoryReturn,
    SupportCategory.account => supportCategoryAccount,
    SupportCategory.general => supportCategoryGeneral,
  };
}

IconData supportCategoryIcon(SupportCategory category) => switch (category) {
  SupportCategory.order => Icons.shopping_bag_outlined,
  SupportCategory.payment => Icons.payments_outlined,
  SupportCategory.returns => Icons.assignment_return_outlined,
  SupportCategory.account => Icons.person_outline_rounded,
  SupportCategory.general => Icons.chat_bubble_outline_rounded,
};

/// A reply waiting for her is the one status worth drawing the eye to.
DsBadgeTone supportStatusTone(SupportTicketStatus status) => switch (status) {
  SupportTicketStatus.open => DsBadgeTone.info,
  SupportTicketStatus.pending => DsBadgeTone.primary,
  SupportTicketStatus.resolved => DsBadgeTone.success,
  SupportTicketStatus.closed => DsBadgeTone.neutral,
};
