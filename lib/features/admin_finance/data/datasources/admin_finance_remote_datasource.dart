import 'package:ohara/core/shared/value_objects/money.dart';
import 'package:ohara/features/admin_finance/data/models/carrier_payable_model.dart';
import 'package:ohara/features/admin_finance/data/models/finance_overview_model.dart';
import 'package:ohara/features/admin_finance/data/models/pending_transfer_model.dart';
import 'package:ohara/features/admin_finance/domain/entities/carrier_payable.dart';

abstract interface class AdminFinanceRemoteDataSource {
  Future<FinanceOverviewModel> loadOverview();

  /// Pulls the exchange rate now instead of waiting for the morning run.
  Future<String> syncExchangeRate();

  /// Q51 — transfers waiting for finance to match them.
  Future<List<PendingTransferModel>> loadPendingTransfers();

  Future<void> confirmTransfer(String paymentId);

  Future<void> rejectTransfer(String paymentId, String reason);

  /// Delivery fees owed to each carrier, beside the cash it holds of ours.
  Future<List<CarrierPayableModel>> loadCarrierPayables();

  /// Pays a carrier; [reference] makes a retried request safe.
  Future<void> payCarrier({
    required String courierId,
    required Money amount,
    required CarrierPaymentMethod method,
    required String reference,
    String? note,
  });
}
