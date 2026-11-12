import 'package:ohara/features/admin/data/models/admin_briefing_model.dart';
import 'package:ohara/features/admin/data/models/admin_console_model.dart';
import 'package:ohara/features/admin/data/models/admin_stats_model.dart';
import 'package:ohara/features/admin/data/models/analytics_dashboard_model.dart';
import 'package:ohara/features/admin/data/models/notification_analytics_model.dart';
import 'package:ohara/features/admin/domain/entities/admin_console_entity.dart';

abstract interface class AdminRemoteDataSource {
  /// What needs attention today, ordered by how much.
  Future<AdminBriefing> getBriefing({int windowDays});

  Future<AdminStatsModel> getStats();

  /// One page of an admin list.
  ///
  /// [query] and [status] are sent to the server rather than applied to the
  /// rows already in hand: filtering a page client-side answers "is she in the
  /// twenty-five I am holding", which is not the question an operator typed.
  Future<AdminConsoleSectionModel> getSection({
    required String key,
    required String title,
    required String endpoint,
    int page,
    int limit,
    String? query,
    String? status,
  });

  Future<AnalyticsDashboardModel> getAnalyticsDashboard({
    DateTime? start,
    DateTime? end,
  });

  /// Delivery, campaign and event tallies for the notification engine.
  Future<NotificationAnalytics> getNotificationAnalytics();

  Future<void> createNotificationCampaign(Map<String, dynamic> payload);

  Future<void> runNotificationCampaign(String campaignId);

  /// How many accounts the campaign would reach, without sending it.
  Future<int> getCampaignAudience(String campaignId);

  // Governance actions. Each mirrors one write route on AdminController.

  /// `true` when the server held the change for a second person.
  Future<bool> updateUser(String id, Map<String, dynamic> payload);

  Future<void> updateProduct(String id, Map<String, dynamic> payload);

  Future<void> updateSupportTicket(String id, Map<String, dynamic> payload);

  Future<void> updateModerationCase(String id, Map<String, dynamic> payload);

  Future<void> updateReport(String id, Map<String, dynamic> payload);

  Future<void> createCommissionRule(Map<String, dynamic> payload);

  Future<bool> updateCommissionLedger(String id, Map<String, dynamic> payload);

  Future<bool> upsertSystemSetting(Map<String, dynamic> payload);

  Future<void> decideApproval(String id, {required bool approve, String? note});

  /// Support calling off what can still be called off, refunding what was paid.
  Future<void> cancelOrder(String id, Map<String, dynamic> payload);

  Future<AdminAuditVerdict> verifyAuditChain();

  Future<List<AdminSettingVersion>> settingHistory(String key);

  /// `true` when the rollback was held for a second person.
  Future<bool> rollbackSetting(String key, String versionId);

  /// The trail as a CSV, under the filters the screen is showing.
  Future<AdminExportFile> exportAuditLogs({String? query, String? severity});

  /// The console's one search box, across the sections this seat may open.
  Future<List<AdminSearchHit>> search(String query);

  /// Finishing refunds that are owed and stuck.
  Future<void> refundOrder(String id);

  Future<Map<String, dynamic>> getSellerApplication(String id);

  Future<void> reviewSellerApplication(String id, Map<String, dynamic> payload);

  /// «توثيق الحسابات» — approving, refusing or revoking the badge.
  Future<void> decideAccountVerification(
    String id,
    Map<String, dynamic> payload,
  );
}
