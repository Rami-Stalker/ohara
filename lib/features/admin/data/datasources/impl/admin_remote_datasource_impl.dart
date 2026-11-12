import 'package:dio/dio.dart';
import 'package:ohara/core/errors/error_mapper.dart';
import 'package:ohara/core/network/api_endpoints.dart';
import 'package:ohara/core/network/base_remote_datasource.dart';
import 'package:ohara/features/admin/data/datasources/admin_remote_datasource.dart';
import 'package:ohara/features/admin/data/models/admin_briefing_model.dart';
import 'package:ohara/features/admin/data/models/admin_console_model.dart';
import 'package:ohara/features/admin/data/models/admin_stats_model.dart';
import 'package:ohara/features/admin/data/models/analytics_dashboard_model.dart';
import 'package:ohara/features/admin/data/models/notification_analytics_model.dart';
import 'package:ohara/features/admin/domain/entities/admin_console_entity.dart';

final class AdminRemoteDataSourceImpl extends BaseRemoteDataSource
    implements AdminRemoteDataSource {
  const AdminRemoteDataSourceImpl(super.dio);

  @override
  Future<AdminBriefing> getBriefing({int windowDays = 30}) async {
    final json = await getJson(
      ApiEndpoints.adminBriefing,
      query: {'window_days': windowDays},
    );
    return AdminBriefing.fromJson(json);
  }

  @override
  Future<AdminStatsModel> getStats() async {
    final json = await getJson(ApiEndpoints.adminStats);
    final statsJson = json['stats'] is Map<String, dynamic>
        ? json['stats'] as Map<String, dynamic>
        : json;
    return AdminStatsModel.fromJson(statsJson);
  }

  @override
  Future<AdminConsoleSectionModel> getSection({
    required String key,
    required String title,
    required String endpoint,
    int page = 1,
    int limit = 25,
    String? query,
    String? status,
  }) async {
    try {
      final response = await dio.get<dynamic>(
        endpoint,
        queryParameters: {
          'page': page,
          'limit': limit,
          if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
          if (status != null && status.isNotEmpty) 'status': status,
        },
      );
      final data = response.data;
      if (data is List) {
        return AdminConsoleSectionModel.fromList(
          key: key,
          title: title,
          items: data,
        );
      }
      if (data is Map<String, dynamic>) {
        return AdminConsoleSectionModel.fromMap(
          key: key,
          title: title,
          json: data,
        );
      }
      return AdminConsoleSectionModel.fromList(
        key: key,
        title: title,
        items: const [],
      );
    } on DioException catch (error) {
      throw ErrorMapper.fromDio(error);
    }
  }

  @override
  Future<AnalyticsDashboardModel> getAnalyticsDashboard({
    DateTime? start,
    DateTime? end,
  }) async {
    final json = await getJson(
      ApiEndpoints.analyticsDashboard,
      query: {
        if (start != null) 'start_date': start.toUtc().toIso8601String(),
        if (end != null) 'end_date': end.toUtc().toIso8601String(),
      },
    );
    return AnalyticsDashboardModel.fromJson(json);
  }

  @override
  Future<NotificationAnalytics> getNotificationAnalytics() async {
    final json = await getJson(ApiEndpoints.notificationAdminAnalytics);
    return NotificationAnalytics.fromJson(json);
  }

  @override
  Future<void> createNotificationCampaign(Map<String, dynamic> payload) async {
    await postJson(ApiEndpoints.notificationAdminCampaigns, body: payload);
  }

  @override
  Future<void> runNotificationCampaign(String campaignId) async {
    await postJson(ApiEndpoints.notificationAdminCampaignRun(campaignId));
  }

  @override
  Future<int> getCampaignAudience(String campaignId) async {
    final json = await getJson(
      ApiEndpoints.notificationAdminCampaignAudience(campaignId),
    );
    return (json['recipients'] as num?)?.toInt() ?? 0;
  }

  @override
  Future<bool> updateUser(String id, Map<String, dynamic> payload) async {
    return _held(await patchJson(ApiEndpoints.adminUser(id), body: payload));
  }

  /// The server answers a held change with `approval_required` instead of
  /// the changed record.
  bool _held(Map<String, dynamic> json) => json['approval_required'] == true;

  @override
  Future<void> cancelOrder(String id, Map<String, dynamic> payload) async {
    await postJson(ApiEndpoints.adminOrderCancel(id), body: payload);
  }

  @override
  Future<List<AdminSettingVersion>> settingHistory(String key) async {
    final json = await getJson(ApiEndpoints.adminSystemSettingHistory(key));
    final items = json['items'];
    if (items is! List) return const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(AdminSettingVersion.fromJson)
        .toList(growable: false);
  }

  @override
  Future<bool> rollbackSetting(String key, String versionId) async => _held(
    await postJson(
      ApiEndpoints.adminSystemSettingRollback(key),
      body: {'version_id': versionId},
    ),
  );

  @override
  Future<AdminAuditVerdict> verifyAuditChain() async =>
      AdminAuditVerdict.fromJson(await getJson(ApiEndpoints.adminAuditVerify));

  @override
  Future<AdminExportFile> exportAuditLogs({
    String? query,
    String? severity,
  }) async {
    try {
      final response = await dio.get<List<int>>(
        ApiEndpoints.adminAuditExport,
        queryParameters: {
          if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
          if (severity != null && severity.isNotEmpty) 'status': severity,
        },
        options: Options(responseType: ResponseType.bytes),
      );
      final disposition =
          // l10n-ignore: an HTTP header name
          response.headers.value('content-disposition') ?? '';
      final name = RegExp(r'filename="?([^";]+)"?').firstMatch(disposition);
      return AdminExportFile(
        bytes: response.data ?? const <int>[],
        // l10n-ignore: a file name, not copy
        filename: name?.group(1) ?? 'ohara-audit.csv',
      );
    } on DioException catch (error) {
      throw ErrorMapper.fromDio(error);
    }
  }

  @override
  Future<List<AdminSearchHit>> search(String query) async {
    final json = await getJson(ApiEndpoints.adminSearch, query: {'q': query});
    final hits = json['hits'];
    if (hits is! List) return const [];
    return hits
        .whereType<Map<String, dynamic>>()
        .map(AdminSearchHit.fromJson)
        .toList(growable: false);
  }

  @override
  Future<void> refundOrder(String id) async {
    await postJson(ApiEndpoints.adminOrderRefund(id));
  }

  @override
  Future<void> decideApproval(
    String id, {
    required bool approve,
    String? note,
  }) async {
    await postJson(
      approve
          ? ApiEndpoints.adminApprovalApprove(id)
          : ApiEndpoints.adminApprovalReject(id),
      body: {if (note != null && note.trim().isNotEmpty) 'note': note.trim()},
    );
  }

  @override
  Future<void> updateProduct(String id, Map<String, dynamic> payload) async {
    await patchJson(ApiEndpoints.adminProduct(id), body: payload);
  }

  @override
  Future<void> updateSupportTicket(
    String id,
    Map<String, dynamic> payload,
  ) async {
    await patchJson(ApiEndpoints.adminSupportTicket(id), body: payload);
  }

  @override
  Future<void> updateModerationCase(
    String id,
    Map<String, dynamic> payload,
  ) async {
    await patchJson(ApiEndpoints.adminModerationCase(id), body: payload);
  }

  @override
  Future<void> updateReport(String id, Map<String, dynamic> payload) async {
    await patchJson(ApiEndpoints.adminReport(id), body: payload);
  }

  @override
  Future<void> createCommissionRule(Map<String, dynamic> payload) async {
    await postJson(ApiEndpoints.adminCommissionRules, body: payload);
  }

  @override
  Future<bool> updateCommissionLedger(
    String id,
    Map<String, dynamic> payload,
  ) async {
    return _held(
      await patchJson(ApiEndpoints.adminCommissionLedger(id), body: payload),
    );
  }

  @override
  Future<bool> upsertSystemSetting(Map<String, dynamic> payload) async {
    return _held(
      await postJson(ApiEndpoints.adminSystemSettings, body: payload),
    );
  }

  @override
  Future<Map<String, dynamic>> getSellerApplication(String id) {
    return getJson(ApiEndpoints.adminSellerApplication(id));
  }

  @override
  Future<void> reviewSellerApplication(
    String id,
    Map<String, dynamic> payload,
  ) async {
    await patchJson(
      ApiEndpoints.adminSellerApplicationReview(id),
      body: payload,
    );
  }

  @override
  Future<void> decideAccountVerification(
    String id,
    Map<String, dynamic> payload,
  ) async {
    await patchJson(ApiEndpoints.adminAccountVerification(id), body: payload);
  }
}
