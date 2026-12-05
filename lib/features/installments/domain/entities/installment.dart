import 'package:equatable/equatable.dart';
import 'package:ohara/core/shared/value_objects/money.dart';

/// «قسّطيها» — a down payment now, the rest in monthly instalments, no
/// interest and no fees. Every figure here comes from the server; the client
/// only displays the split it was given.

/// One way to split a total: [count] instalments after [downPayment].
class InstallmentOption extends Equatable {
  const InstallmentOption({
    required this.count,
    required this.intervalDays,
    required this.total,
    required this.downPayment,
    required this.financed,
    required this.installments,
  });

  final int count;
  final int intervalDays;
  final Money total;
  final Money downPayment;
  final Money financed;

  /// One amount per instalment, in order.
  final List<Money> installments;

  /// The figure she plans around: the first (and usually every) instalment.
  Money get monthly => installments.first;

  @override
  List<Object?> get props => [count, total, downPayment, installments];
}

/// Whether she may split this total, and how.
class InstallmentQuote extends Equatable {
  const InstallmentQuote({
    required this.eligible,
    required this.options,
    this.reason,
    this.reasonCode,
    this.tier,
  });

  const InstallmentQuote.unavailable()
    : eligible = false,
      options = const [],
      reason = null,
      reasonCode = null,
      tier = null;

  /// Signed out: the one reason the client knows without asking.
  const InstallmentQuote.guest()
    : eligible = false,
      options = const [],
      reason = null,
      reasonCode = 'GUEST',
      tier = null;

  final bool eligible;

  /// Already in Arabic, written for her — shown as-is.
  final String? reason;
  final String? reasonCode;

  /// `standard` or `trusted`.
  final String? tier;
  final List<InstallmentOption> options;

  /// A guest is told to sign in; worth showing the teaser for.
  bool get needsSignIn => reasonCode == 'GUEST';

  /// The longest split on offer — what the product page advertises.
  InstallmentOption? get longest => options.isEmpty ? null : options.last;

  @override
  List<Object?> get props => [eligible, reasonCode, options];
}

enum InstallmentPlanStatus {
  awaitingDownPayment,
  active,
  completed,
  defaulted,
  cancelled;

  static InstallmentPlanStatus fromWire(String? value) => switch (value) {
    'awaiting_down_payment' => awaitingDownPayment,
    'completed' => completed,
    'defaulted' => defaulted,
    'cancelled' => cancelled,
    _ => active,
  };

  bool get isOpen => this == awaitingDownPayment || this == active || this == defaulted;
}

enum InstallmentStatus {
  due,

  /// She sent a transfer reference; finance has not matched it yet.
  submitted,
  paid,

  /// Cleared by a cancellation or a return rather than a payment.
  waived;

  static InstallmentStatus fromWire(String? value) => switch (value) {
    'submitted' => submitted,
    'paid' => paid,
    'waived' => waived,
    _ => due,
  };
}

class Installment extends Equatable {
  const Installment({
    required this.id,
    required this.sequence,
    required this.amount,
    required this.status,
    required this.overdue,
    this.dueAt,
    this.paidAt,
    this.method,
    this.reference,
    this.rejectionReason,
  });

  final String id;
  final int sequence;
  final Money amount;
  final InstallmentStatus status;
  final bool overdue;
  final DateTime? dueAt;
  final DateTime? paidAt;
  final String? method;
  final String? reference;

  /// Why finance could not match her last transfer, when it could not.
  final String? rejectionReason;

  bool get isPayable => status == InstallmentStatus.due;

  @override
  List<Object?> get props => [id, status, amount, dueAt, rejectionReason];
}

class InstallmentPlan extends Equatable {
  const InstallmentPlan({
    required this.id,
    required this.orderId,
    required this.status,
    required this.total,
    required this.downPayment,
    required this.financed,
    required this.paidInstallments,
    required this.outstanding,
    required this.installmentCount,
    required this.installments,
    required this.createdAt,
    this.orderNumber,
    this.nextInstallmentId,
    this.nextDueAt,
  });

  final String id;
  final String orderId;
  final String? orderNumber;
  final InstallmentPlanStatus status;
  final Money total;
  final Money downPayment;
  final Money financed;
  final Money paidInstallments;
  final Money outstanding;
  final int installmentCount;
  final List<Installment> installments;
  final String? nextInstallmentId;
  final DateTime? nextDueAt;
  final DateTime createdAt;

  int get paidCount => installments
      .where((row) => row.status == InstallmentStatus.paid)
      .length;

  bool get hasOverdue => installments.any((row) => row.overdue);

  Installment? get next => nextInstallmentId == null
      ? null
      : installments.where((row) => row.id == nextInstallmentId).firstOrNull;

  /// How far along, 0–1, counting the down payment as the first step.
  double get progress {
    final settled = installments
        .where(
          (row) =>
              row.status == InstallmentStatus.paid ||
              row.status == InstallmentStatus.waived,
        )
        .length;
    final steps = installments.length + 1;
    final downPaid = status != InstallmentPlanStatus.awaitingDownPayment;
    return ((downPaid ? 1 : 0) + settled) / steps;
  }

  @override
  List<Object?> get props => [id, status, outstanding, installments];
}
