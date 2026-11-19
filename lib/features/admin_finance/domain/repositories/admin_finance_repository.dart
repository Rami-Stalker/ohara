import 'package:ohara/core/result/result.dart';
import 'package:ohara/core/shared/value_objects/money.dart';
import 'package:ohara/features/admin_finance/domain/entities/carrier_payable.dart';
import 'package:ohara/features/admin_finance/domain/entities/finance_overview.dart';
import 'package:ohara/features/admin_finance/domain/entities/pending_transfer.dart';

abstract interface class AdminFinanceRepository {
  Future<Result<FinanceOverview>> loadOverview();

  Future<Result<String>> syncExchangeRate();

  Future<Result<List<PendingTransfer>>> loadPendingTransfers();

  Future<Result<void>> confirmTransfer(String paymentId);

  Future<Result<void>> rejectTransfer(String paymentId, String reason);

  Future<Result<List<CarrierPayable>>> loadCarrierPayables();

  Future<Result<void>> payCarrier({
    required String courierId,
    required Money amount,
    required CarrierPaymentMethod method,
    required String reference,
    String? note,
  });
}
