import 'package:ohara/core/network/api_endpoints.dart';
import 'package:ohara/core/network/base_remote_datasource.dart';
import 'package:ohara/core/shared/value_objects/money.dart';
import 'package:ohara/features/installments/domain/entities/installment.dart';

/// `/installments` — «قسّطيها».
abstract interface class InstallmentsRemoteDataSource {
  /// What [total] would split into for whoever is signed in (or a guest).
  Future<InstallmentQuote> quote(Money total);

  Future<List<InstallmentPlan>> plans();

  Future<InstallmentPlan> plan(String id);

  /// Pays one instalment: from the wallet at once, or by transfer with the
  /// receipt number, which finance then matches.
  Future<InstallmentPlan> pay(
    String installmentId, {
    required String method,
    String? reference,
  });
}

final class InstallmentsRemoteDataSourceImpl extends BaseRemoteDataSource
    implements InstallmentsRemoteDataSource {
  const InstallmentsRemoteDataSourceImpl(super.dio);

  @override
  Future<InstallmentQuote> quote(Money total) async => installmentQuoteFromJson(
    await getJson(
      ApiEndpoints.installmentsQuote,
      query: {'amount': total.raw, 'currency': total.currency.wire},
    ),
  );

  @override
  Future<List<InstallmentPlan>> plans() async =>
      (await getList(ApiEndpoints.installments))
          .whereType<Map<String, dynamic>>()
          .map(installmentPlanFromJson)
          .toList(growable: false);

  @override
  Future<InstallmentPlan> plan(String id) =>
      getDecoded(ApiEndpoints.installmentPlan(id), decode: installmentPlanFromJson);

  @override
  Future<InstallmentPlan> pay(
    String installmentId, {
    required String method,
    String? reference,
  }) async => installmentPlanFromJson(
    await postJson(
      ApiEndpoints.installmentPay(installmentId),
      body: {'method': method.toUpperCase(), 'reference': ?reference},
    ),
  );
}

// ── Wire → domain ───────────────────────────────────────────────────────────

InstallmentOption installmentOptionFromJson(Map<String, dynamic> json) =>
    InstallmentOption(
      count: (json['count'] as num?)?.toInt() ?? 0,
      intervalDays: (json['interval_days'] as num?)?.toInt() ?? 30,
      total: Money.fromJson(json['total']),
      downPayment: Money.fromJson(json['down_payment']),
      financed: Money.fromJson(json['financed']),
      installments: (json['installments'] as List<dynamic>? ?? const [])
          .map(Money.fromJson)
          .toList(growable: false),
    );

InstallmentQuote installmentQuoteFromJson(Map<String, dynamic> json) =>
    InstallmentQuote(
      eligible: json['eligible'] == true,
      reason: json['reason'] as String?,
      reasonCode: json['reason_code'] as String?,
      tier: json['tier'] as String?,
      options: (json['plans'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(installmentOptionFromJson)
          .where((option) => option.installments.isNotEmpty)
          .toList(growable: false),
    );

DateTime? _date(dynamic value) =>
    value is String ? DateTime.tryParse(value)?.toLocal() : null;

Installment installmentFromJson(Map<String, dynamic> json) => Installment(
  id: json['id'] as String,
  sequence: (json['sequence'] as num?)?.toInt() ?? 0,
  amount: Money.fromJson(json['amount']),
  status: InstallmentStatus.fromWire(json['status'] as String?),
  overdue: json['overdue'] == true,
  dueAt: _date(json['due_at']),
  paidAt: _date(json['paid_at']),
  method: json['method'] as String?,
  reference: json['reference'] as String?,
  rejectionReason: json['rejection_reason'] as String?,
);

InstallmentPlan installmentPlanFromJson(Map<String, dynamic> json) =>
    InstallmentPlan(
      id: json['id'] as String,
      orderId: json['order_id'] as String? ?? '',
      orderNumber: json['order_number'] as String?,
      status: InstallmentPlanStatus.fromWire(json['status'] as String?),
      total: Money.fromJson(json['total']),
      downPayment: Money.fromJson(json['down_payment']),
      financed: Money.fromJson(json['financed']),
      paidInstallments: Money.fromJson(json['paid_installments']),
      outstanding: Money.fromJson(json['outstanding']),
      installmentCount: (json['installment_count'] as num?)?.toInt() ?? 0,
      nextInstallmentId: json['next_installment_id'] as String?,
      nextDueAt: _date(json['next_due_at']),
      createdAt: _date(json['created_at']) ?? DateTime.now(),
      installments: (json['installments'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(installmentFromJson)
          .toList(growable: false),
    );
