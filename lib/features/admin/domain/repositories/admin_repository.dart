import 'package:ohara/core/result/result.dart';

import 'package:ohara/features/admin/domain/entities/admin_console_entity.dart';
import 'package:ohara/features/admin/domain/entities/admin_stats_entity.dart';
import 'package:ohara/features/admin/domain/entities/analytics_dashboard_entity.dart';

abstract interface class AdminRepository {
  Future<Result<AdminStatsEntity>> getStats();

  Future<Result<AdminConsoleSection>> getSection({
    required String key,
    required String title,
    required String endpoint,
    int page,
    int limit,
    String? query,
    String? status,
  });

  Future<Result<AnalyticsDashboardEntity>> getAnalyticsDashboard({
    DateTime? start,
    DateTime? end,
  });

  Future<Result<void>> createNotificationCampaign(Map<String, dynamic> payload);

  Future<Result<void>> runNotificationCampaign(String campaignId);

  /// How many accounts the campaign would reach, without sending it.
  Future<Result<int>> getCampaignAudience(String campaignId);

  /// `true` when the change was not made but sent to a second person — see
  /// [decideApproval]. The same holds for a commission settlement and a
  /// sensitive setting.
  Future<Result<bool>> updateUser(String id, Map<String, dynamic> payload);

  Future<Result<void>> updateProduct(String id, Map<String, dynamic> payload);

  Future<Result<void>> updateSupportTicket(
    String id,
    Map<String, dynamic> payload,
  );

  Future<Result<void>> updateModerationCase(
    String id,
    Map<String, dynamic> payload,
  );

  Future<Result<void>> updateReport(String id, Map<String, dynamic> payload);

  Future<Result<void>> createCommissionRule(Map<String, dynamic> payload);

  Future<Result<bool>> updateCommissionLedger(
    String id,
    Map<String, dynamic> payload,
  );

  Future<Result<bool>> upsertSystemSetting(Map<String, dynamic> payload);

  Future<Result<void>> cancelOrder(String id, Map<String, dynamic> payload);

  Future<Result<void>> refundOrder(String id);

  Future<Result<List<AdminSearchHit>>> search(String query);

  Future<Result<AdminAuditVerdict>> verifyAuditChain();

  Future<Result<List<AdminSettingVersion>>> settingHistory(String key);

  /// `Success(true)` when the rollback waits for a second person.
  Future<Result<bool>> rollbackSetting(String key, String versionId);

  Future<Result<AdminExportFile>> exportAuditLogs({
    String? query,
    String? severity,
  });

  /// A second person's answer to a held change.
  Future<Result<void>> decideApproval(
    String id, {
    required bool approve,
    String? note,
  });

  Future<Result<Map<String, dynamic>>> getSellerApplication(String id);

  Future<Result<void>> reviewSellerApplication(
    String id,
    Map<String, dynamic> payload,
  );

  Future<Result<void>> decideAccountVerification(
    String id,
    Map<String, dynamic> payload,
  );
}
