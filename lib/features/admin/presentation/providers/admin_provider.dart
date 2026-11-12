import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'package:ohara/core/auth/app_permissions.dart';
import 'package:ohara/core/errors/failure.dart';
import 'package:ohara/core/errors/failure_exception.dart';
import 'package:ohara/core/network/api_endpoints.dart';
import 'package:ohara/core/presentation/providers/core_providers.dart';
import 'package:ohara/core/result/result.dart';
import 'package:ohara/features/admin/data/datasources/admin_remote_datasource.dart';
import 'package:ohara/features/admin/data/datasources/impl/admin_remote_datasource_impl.dart';
import 'package:ohara/features/admin/data/models/admin_briefing_model.dart';
import 'package:ohara/features/admin/data/repositories/admin_repository_impl.dart';
import 'package:ohara/features/admin/domain/entities/admin_console_entity.dart';
import 'package:ohara/features/admin/domain/entities/analytics_dashboard_entity.dart';
import 'package:ohara/features/admin/domain/repositories/admin_repository.dart';
import 'package:ohara/features/admin/domain/usecases/get_admin_stats_usecase.dart';
import 'package:ohara/features/admin/presentation/providers/admin_actions.dart';
import 'package:ohara/features/admin/presentation/providers/admin_dashboard_notifier.dart';
import 'package:ohara/features/admin/presentation/providers/admin_state.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/experience/presentation/providers/role_experience_provider.dart';

final adminRemoteDataSourceProvider = Provider<AdminRemoteDataSource>(
  (ref) => AdminRemoteDataSourceImpl(ref.watch(dioProvider)),
);

final adminRepositoryProvider = Provider<AdminRepository>(
  (ref) => AdminRepositoryImpl(remote: ref.watch(adminRemoteDataSourceProvider)),
);

final getAdminStatsUseCaseProvider = Provider(
  (ref) => GetAdminStatsUseCase(ref.watch(adminRepositoryProvider)),
);

final adminDashboardNotifierProvider =
    StateNotifierProvider<AdminDashboardNotifier, AdminDashboardState>((ref) {
      return AdminDashboardNotifier(
        getAdminStatsUseCase: ref.watch(getAdminStatsUseCaseProvider),
      );
    });

class AnalyticsDateRange {
  const AnalyticsDateRange({this.start, this.end});

  final DateTime? start;
  final DateTime? end;
}

final analyticsDateRangeProvider = StateProvider<AnalyticsDateRange>((ref) {
  final end = DateTime.now();
  return AnalyticsDateRange(
    start: end.subtract(const Duration(days: 30)),
    end: end,
  );
});

/// What the marketplace thinks somebody should look at today.
///
/// Reads the datasource directly rather than going through a repository and a
/// use case. Those layers exist to hold mapping and business rules, and there
/// are none here — the server has already decided what the findings are, in
/// what order, and what to do about each. A pass-through repository would add
/// two files and no meaning.
final adminBriefingProvider = FutureProvider<AdminBriefing>((ref) async {
  return ref.watch(adminRemoteDataSourceProvider).getBriefing(windowDays: 30);
});

/// Whether this operator may read the briefing at all.
///
/// The home is opened with `admin:dashboard`; the briefing behind it is served
/// under `analytics:read`, and a content moderator holds the first without the
/// second. She was asked for it anyway, refused, and greeted every morning by
/// «تعذّر تحميل الموجز» — a failure notice for something that was never hers
/// to read. An empty set is "we were not told", as everywhere else here.
final adminBriefingAccessProvider = Provider<bool>((ref) {
  final permissions = ref.watch(currentPermissionsProvider);
  return permissions.isEmpty ||
      permissions.contains(AppPermissions.analyticsRead);
});

/// The console's search box, as the jump palette calls it. A failure is an
/// empty answer: the palette still offers the sections, and a search that
/// could not be run is not worth an error over a dialog she is typing in.
final adminRecordSearchProvider =
    Provider<Future<List<AdminSearchHit>> Function(String)>((ref) {
      final repository = ref.watch(adminRepositoryProvider);
      return (query) async => (await repository.search(query)).when(
        success: (hits) => hits,
        error: (_) => const <AdminSearchHit>[],
      );
    });

/// How many are waiting behind one of the console's doors.
///
/// Each review queue already reports its own backlog beside the page it
/// returns — `pending` for the two application queues, `open` for support,
/// moderation and reports — so this asks for a single row and reads that
/// figure. Null when the queue could not be read, which the home renders as a
/// door with no count rather than as «0»: a quiet queue and an unreadable one
/// must not look alike.
final adminQueueDepthProvider = FutureProvider.autoDispose
    .family<int?, String>((ref, sectionKey) async {
      final config = adminSectionConfigs[sectionKey];
      final summaryKey = adminQueueSummaryKeys[sectionKey];
      if (config == null || summaryKey == null) return null;
      // The rail and the home both read these, and the rail is rebuilt on
      // every navigation. Held for a minute, a count is asked for once per
      // minute of browsing rather than once per page.
      final link = ref.keepAlive();
      final timer = Timer(const Duration(minutes: 1), link.close);
      ref.onDispose(timer.cancel);
      final result = await ref
          .watch(adminRepositoryProvider)
          .getSection(
            key: config.key,
            title: config.title,
            endpoint: config.endpoint,
            limit: 1,
          );
      return switch (result) {
        Success(:final data) => int.tryParse(data.summary[summaryKey] ?? ''),
        Error() => null,
      };
    });

/// The field each queue names its backlog by, as the API sends it.
const adminQueueSummaryKeys = {
  'sellerApplications': 'pending',
  'accountVerifications': 'pending',
  'approvals': 'pending',
  'moderation': 'open',
  'support': 'open',
  'reports': 'open',
};

/// The signed-in operator's name, for the greeting on the console's home.
final adminOperatorNameProvider = Provider<String?>((ref) {
  final name = ref.watch(
    authNotifierProvider.select((state) => state.user?.name),
  );
  final trimmed = name?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  // The first name only: «مساء الخير، سلمى», not her full legal name.
  return trimmed.split(RegExp(r'\s+')).first;
});

final analyticsDashboardProvider = FutureProvider<AnalyticsDashboardEntity>((
  ref,
) async {
  final range = ref.watch(analyticsDateRangeProvider);
  final result = await ref
      .watch(adminRepositoryProvider)
      .getAnalyticsDashboard(start: range.start, end: range.end);
  return switch (result) {
    Success(:final data) => data,
    Error(:final failure) => throw FailureException(failure),
  };
});

/// One screen of the console.
///
/// [permission] is what the API demands to *read* the section and
/// [writePermission] what it demands to change anything in it. Both live here
/// rather than in the shell so the navigation, the screen, and the row actions
/// all answer the same question from one source.
@immutable
class AdminSectionConfig {
  const AdminSectionConfig({
    required this.key,
    required this.title,
    required this.endpoint,
    required this.permission,
    this.writePermission,
    this.statusFilters = const [],
    this.defaultStatus,
  });

  final String key;
  final String title;
  final String endpoint;
  final String permission;
  final String? writePermission;

  /// Queue filters offered above the list, sent to the server as `status`.
  final List<String> statusFilters;

  /// The filter the screen opens on.
  ///
  /// A review queue should open on the work, not on the archive — the seller
  /// applications screen is useless if the six approved stores from last month
  /// are what an operator sees first.
  final String? defaultStatus;

  List<AdminRecordAction> get actions => adminSectionActions[key] ?? const [];

  AdminRecordAction? get createAction => adminSectionCreateActions[key];

  @override
  bool operator ==(Object other) =>
      other is AdminSectionConfig && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

/// Failures this layer raises itself, named so the screen can localise them.
abstract final class AdminFailureCodes {
  static const sectionHasNoActions = 'admin.section_has_no_actions';
  static const sectionHasNoCreate = 'admin.section_has_no_create';
}

const adminSectionConfigs = {
  'users': AdminSectionConfig(
    key: 'users',
    title: 'User management',
    endpoint: ApiEndpoints.adminUsers,
    permission: AppPermissions.userManage,
    writePermission: AppPermissions.userManage,
  ),
  'sellers': AdminSectionConfig(
    key: 'sellers',
    title: 'Seller management',
    endpoint: ApiEndpoints.adminSellers,
    permission: AppPermissions.sellerVerificationReview,
  ),
  'sellerApplications': AdminSectionConfig(
    key: 'sellerApplications',
    title: 'Seller applications',
    endpoint: ApiEndpoints.adminSellerApplications,
    permission: AppPermissions.sellerVerificationReview,
    writePermission: AppPermissions.sellerVerificationReview,
    statusFilters: [
      'PENDING',
      'UNDER_REVIEW',
      'NEEDS_MORE_DOCUMENTS',
      'APPROVED',
      'REJECTED',
    ],
    defaultStatus: 'PENDING',
  ),
  // «توثيق الحسابات» — the queue behind the badge. Its own section rather
  // than a filter on Users, because granting it is a public claim Ohara makes
  // about a real woman and the decision needs its own record.
  'accountVerifications': AdminSectionConfig(
    key: 'accountVerifications',
    title: 'Account verification',
    endpoint: ApiEndpoints.adminAccountVerifications,
    permission: AppPermissions.userManage,
    writePermission: AppPermissions.userManage,
    statusFilters: [
      'PENDING',
      'UNDER_REVIEW',
      'NEEDS_MORE_INFO',
      'APPROVED',
      'REJECTED',
      'REVOKED',
    ],
    defaultStatus: 'PENDING',
  ),
  'products': AdminSectionConfig(
    key: 'products',
    title: 'Product management',
    endpoint: ApiEndpoints.adminProducts,
    permission: AppPermissions.productManage,
    writePermission: AppPermissions.productManage,
    statusFilters: ['ACTIVE', 'DRAFT', 'OUT_OF_STOCK', 'ARCHIVED'],
  ),
  'orders': AdminSectionConfig(
    key: 'orders',
    title: 'Order management',
    endpoint: ApiEndpoints.adminOrders,
    permission: AppPermissions.orderRead,
  ),
  'financials': AdminSectionConfig(
    key: 'financials',
    title: 'Financial management',
    endpoint: ApiEndpoints.adminFinancials,
    permission: AppPermissions.financeRead,
  ),
  'commissions': AdminSectionConfig(
    key: 'commissions',
    title: 'Commission management',
    endpoint: ApiEndpoints.adminCommissions,
    permission: AppPermissions.financeRead,
    writePermission: AppPermissions.financeWrite,
    statusFilters: ['PENDING', 'EARNED', 'PAID', 'REVERSED'],
  ),
  'analytics': AdminSectionConfig(
    key: 'analytics',
    title: 'Reports and analytics',
    endpoint: ApiEndpoints.adminAnalytics,
    permission: AppPermissions.analyticsRead,
  ),
  'reports': AdminSectionConfig(
    key: 'reports',
    title: 'Reports',
    endpoint: ApiEndpoints.adminReports,
    permission: AppPermissions.supportRead,
    writePermission: AppPermissions.supportWrite,
    statusFilters: ['OPEN', 'REVIEWING', 'RESOLVED', 'DISMISSED'],
  ),
  'moderation': AdminSectionConfig(
    key: 'moderation',
    title: 'Moderation tools',
    endpoint: ApiEndpoints.adminModeration,
    permission: AppPermissions.contentModerate,
    writePermission: AppPermissions.contentModerate,
    statusFilters: ['OPEN', 'APPROVED', 'REJECTED', 'ESCALATED'],
  ),
  'support': AdminSectionConfig(
    key: 'support',
    title: 'Support management',
    endpoint: ApiEndpoints.adminSupport,
    permission: AppPermissions.supportRead,
    writePermission: AppPermissions.supportWrite,
    statusFilters: ['OPEN', 'PENDING', 'RESOLVED', 'CLOSED'],
  ),
  // «الموافقات» — changes one person asked for and a second must allow.
  // Readable with the audit trail; answering one is judged by the server on
  // the permission the change itself demands.
  'approvals': AdminSectionConfig(
    key: 'approvals',
    title: 'Approvals',
    endpoint: ApiEndpoints.adminApprovals,
    permission: AppPermissions.auditRead,
    writePermission: AppPermissions.auditRead,
    statusFilters: ['PENDING', 'APPROVED', 'REJECTED', 'CANCELLED', 'EXPIRED'],
    defaultStatus: 'PENDING',
  ),
  'audit': AdminSectionConfig(
    key: 'audit',
    title: 'Audit logs',
    endpoint: ApiEndpoints.adminAuditLogs,
    permission: AppPermissions.auditRead,
    statusFilters: ['CRITICAL', 'WARNING', 'INFO'],
  ),
  'settings': AdminSectionConfig(
    key: 'settings',
    title: 'System settings',
    endpoint: ApiEndpoints.adminSystemSettings,
    permission: AppPermissions.authorizationManage,
    writePermission: AppPermissions.authorizationManage,
  ),
  'campaigns': AdminSectionConfig(
    key: 'campaigns',
    title: 'Notification campaigns',
    endpoint: ApiEndpoints.notificationAdminCampaigns,
    permission: AppPermissions.adminDashboard,
    writePermission: AppPermissions.adminDashboard,
  ),
};

/// What one section screen is showing, including how it got there.
@immutable
class AdminSectionState {
  const AdminSectionState({
    this.section,
    this.isLoading = true,
    this.isLoadingMore = false,
    this.error,
    this.query = '',
    this.status,
  });

  final AdminConsoleSection? section;
  final bool isLoading;
  final bool isLoadingMore;
  final String? error;
  final String query;
  final String? status;

  List<AdminRecord> get records => section?.records ?? const [];
  bool get hasMore => section?.hasMore ?? false;
  int get total => section?.total ?? 0;

  AdminSectionState copyWith({
    AdminConsoleSection? section,
    bool? isLoading,
    bool? isLoadingMore,
    String? error,
    bool clearError = false,
    String? query,
    String? status,
    bool clearStatus = false,
  }) {
    return AdminSectionState(
      section: section ?? this.section,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      error: clearError ? null : (error ?? this.error),
      query: query ?? this.query,
      status: clearStatus ? null : (status ?? this.status),
    );
  }
}

class AdminSectionNotifier extends StateNotifier<AdminSectionState> {
  AdminSectionNotifier({required this.repository, required this.config})
    : super(AdminSectionState(status: config.defaultStatus)) {
    load();
  }

  final AdminRepository repository;
  final AdminSectionConfig config;

  static const _pageSize = 25;

  Future<void> load() async {
    state = state.copyWith(isLoading: true, clearError: true);
    final result = await _fetch(page: 1);
    if (!mounted) return;
    state = switch (result) {
      Success(:final data) => state.copyWith(
        section: data,
        isLoading: false,
        clearError: true,
      ),
      Error(:final failure) => state.copyWith(
        isLoading: false,
        error: failure.message,
      ),
    };
  }

  /// Asks the server for the next page and appends it.
  ///
  /// Guarded on `isLoadingMore` because a long list can fire the trigger twice
  /// before the first response lands, and the second call would ask for the
  /// same page and duplicate every row in it.
  Future<void> loadMore() async {
    final current = state.section;
    if (current == null || !current.hasMore || state.isLoadingMore) return;
    state = state.copyWith(isLoadingMore: true);
    final result = await _fetch(page: current.page + 1);
    if (!mounted) return;
    state = switch (result) {
      Success(:final data) => state.copyWith(
        section: current.appending(data),
        isLoadingMore: false,
      ),
      Error(:final failure) => state.copyWith(
        isLoadingMore: false,
        error: failure.message,
      ),
    };
  }

  Future<void> search(String query) {
    if (query == state.query) return Future<void>.value();
    state = state.copyWith(query: query);
    return load();
  }

  Future<void> filterByStatus(String? status) {
    if (status == state.status) return Future<void>.value();
    state = status == null
        ? state.copyWith(clearStatus: true)
        : state.copyWith(status: status);
    return load();
  }

  Future<Result<AdminConsoleSection>> _fetch({required int page}) {
    return repository.getSection(
      key: config.key,
      title: config.title,
      endpoint: config.endpoint,
      page: page,
      limit: _pageSize,
      query: state.query,
      status: state.status,
    );
  }
}

final adminSectionNotifierProvider = StateNotifierProvider.autoDispose
    .family<AdminSectionNotifier, AdminSectionState, AdminSectionConfig>((
      ref,
      config,
    ) {
      return AdminSectionNotifier(
        repository: ref.watch(adminRepositoryProvider),
        config: config,
      );
    });

/// Sends one record action to the route that owns it.
///
/// The section screen is generic; the API is not. This is the single place
/// that knows a moderation decision goes to `/admin/moderation/:id` and a
/// settings edit goes to a `POST` with no id at all, which keeps that mapping
/// out of the widget tree entirely.
final adminMutationProvider = Provider<AdminMutations>(
  (ref) => AdminMutations(ref.watch(adminRepositoryProvider)),
);

class AdminMutations {
  const AdminMutations(this._repository);

  final AdminRepository _repository;

  /// `Success(true)` means the change was not made: the server held it for a
  /// second person, and the screen must say so rather than «تم».
  Future<Result<bool>> submit({
    required String sectionKey,
    required String recordId,
    required Map<String, dynamic> payload,
  }) {
    Future<Result<bool>> done(Future<Result<void>> write) async =>
        (await write).map((_) => false);

    return switch (sectionKey) {
      'users' => _repository.updateUser(recordId, payload),
      // Two actions on one section; the form says which as a constant field,
      // and it is not part of what the API is sent.
      'orders' => done(
        payload['intent'] == 'refund'
            ? _repository.refundOrder(recordId)
            : _repository.cancelOrder(
                recordId,
                Map.of(payload)..remove('intent'),
              ),
      ),
      'products' => done(_repository.updateProduct(recordId, payload)),
      'support' => done(_repository.updateSupportTicket(recordId, payload)),
      'moderation' => done(
        _repository.updateModerationCase(recordId, payload),
      ),
      'reports' => done(_repository.updateReport(recordId, payload)),
      'commissions' => _repository.updateCommissionLedger(recordId, payload),
      'settings' => _repository.upsertSystemSetting(payload),
      'sellerApplications' => done(
        _repository.reviewSellerApplication(recordId, payload),
      ),
      'accountVerifications' => done(
        _repository.decideAccountVerification(recordId, payload),
      ),
      // The form sends which way the decision went as a constant field.
      'approvals' => done(
        _repository.decideApproval(
          recordId,
          approve: payload['decision'] == 'approve',
          note: payload['note'] as String?,
        ),
      ),
      // A code, not a sentence: this notifier has no `BuildContext`, and a
      // section with no handler is a gap in the console rather than something
      // the operator did wrong. The screen turns the code into her language.
      _ => Future.value(
        const Error<bool>(
          ValidationFailure('', code: AdminFailureCodes.sectionHasNoActions),
        ),
      ),
    };
  }

  Future<Result<bool>> create({
    required String sectionKey,
    required Map<String, dynamic> payload,
  }) async {
    return switch (sectionKey) {
      'commissions' => (await _repository.createCommissionRule(
        payload,
      )).map((_) => false),
      'settings' => await _repository.upsertSystemSetting(payload),
      _ => const Error<bool>(
        ValidationFailure('', code: AdminFailureCodes.sectionHasNoCreate),
      ),
    };
  }
}
