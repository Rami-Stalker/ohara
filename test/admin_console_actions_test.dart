// The console's governance actions: who is offered them, and what they send.
//
// Until this suite the admin surface had no test that touched a write at all,
// because there were no writes — every screen listed records and stopped. The
// two things worth pinning are the two that go wrong quietly: an action offered
// to someone who cannot perform it, and an action that sends the wrong payload
// to the right-looking endpoint.
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ohara/core/auth/app_permissions.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/errors/failure.dart';
import 'package:ohara/core/localization/app_localizations.dart';
import 'package:ohara/core/result/result.dart';
import 'package:ohara/features/admin/domain/entities/admin_console_entity.dart';
import 'package:ohara/features/admin/domain/entities/admin_stats_entity.dart';
import 'package:ohara/features/admin/domain/entities/analytics_dashboard_entity.dart';
import 'package:ohara/features/admin/domain/repositories/admin_repository.dart';
import 'package:ohara/features/admin/presentation/providers/admin_actions.dart';
import 'package:ohara/features/admin/presentation/providers/admin_provider.dart';
import 'package:ohara/features/admin/presentation/screens/admin_section_screen.dart';
import 'package:ohara/features/experience/presentation/providers/role_experience_provider.dart';
import 'package:ohara/l10n/app_localizations.dart' as gen;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(_stubPlatformChannels);

  group('the action catalogue', () {
    test('offers nothing on a read-only section', () {
      // Orders were read-only until support could cancel and refund from
      // here; the audit trail and the ledger stay records, not forms.
      expect(adminSectionConfigs['audit']!.actions, isEmpty);
      expect(adminSectionConfigs['financials']!.actions, isEmpty);
    });

    test('names a permission on every action it offers', () {
      for (final config in adminSectionConfigs.values) {
        for (final action in config.actions) {
          expect(
            action.permission,
            isNotEmpty,
            reason:
                '${config.key}/${action.id} would be offered to every operator',
          );
        }
      }
    });

    test('never offers to grant the last unrevocable role', () {
      final roleAction = adminSectionConfigs['users']!.actions.firstWhere(
        (action) => action.id == 'role',
      );
      final choices = roleAction.fields
          .firstWhere((field) => field.key == 'role')
          .choices
          .map((choice) => choice.value);

      expect(choices, isNot(contains('SUPER_ADMIN')));
      expect(choices, contains('FINANCE_ADMIN'));
    });

    test('does not offer a role change it would turn into a demotion', () {
      final roleAction = adminSectionConfigs['users']!.actions.firstWhere(
        (action) => action.id == 'role',
      );

      // The form cannot show SUPER_ADMIN, so it would open on its first
      // choice and an apply would demote her to a shopper.
      final top = _record(raw: const {'id': 'u0', 'role': 'super_admin'});
      final staff = _record(raw: const {'id': 'u3', 'role': 'support'});
      final shopper = _record(raw: const {'id': 'u4', 'role': 'customer'});

      expect(roleAction.appliesTo(top), isFalse);
      expect(roleAction.appliesTo(staff), isTrue);
      expect(roleAction.appliesTo(shopper), isTrue);
    });

    test('a ticket is taken once, and only its owner row offers release', () {
      final actions = adminSectionConfigs['support']!.actions;
      final claim = actions.firstWhere((action) => action.id == 'claim');
      final release = actions.firstWhere((action) => action.id == 'release');

      final free = _record(raw: const {'id': 't1', 'status': 'OPEN'});
      final owned = _record(
        raw: const {'id': 't2', 'status': 'OPEN', 'assigned_to': 'agent-1'},
      );
      final closed = _record(raw: const {'id': 't3', 'status': 'CLOSED'});

      expect(claim.appliesTo(free), isTrue);
      expect(release.appliesTo(free), isFalse);
      expect(claim.appliesTo(owned), isFalse);
      expect(release.appliesTo(owned), isTrue);
      // Nothing to own in a conversation nobody can answer.
      expect(claim.appliesTo(closed), isFalse);
    });

    test('a decided moderation case is not offered for a second decision', () {
      final decide = adminSectionConfigs['moderation']!.actions.single;

      expect(decide.appliesTo(_record(raw: const {'status': 'OPEN'})), isTrue);
      expect(
        decide.appliesTo(_record(raw: const {'status': 'ESCALATED'})),
        isTrue,
      );
      // The decision was enforced on the post; flipping it here would not
      // put the post back.
      expect(
        decide.appliesTo(_record(raw: const {'status': 'APPROVED'})),
        isFalse,
      );
      expect(
        decide.appliesTo(_record(raw: const {'status': 'REJECTED'})),
        isFalse,
      );
    });

    test('a held change is answered once, and only while it waits', () {
      final actions = adminSectionConfigs['approvals']!.actions;
      expect(actions.map((a) => a.id), ['approve', 'reject']);

      final waiting = _record(raw: const {'id': 'r1', 'status': 'PENDING'});
      final answered = _record(raw: const {'id': 'r2', 'status': 'APPROVED'});
      final lapsed = _record(raw: const {'id': 'r3', 'status': 'EXPIRED'});

      for (final action in actions) {
        expect(action.appliesTo(waiting), isTrue);
        expect(action.appliesTo(answered), isFalse);
        expect(action.appliesTo(lapsed), isFalse);
      }
      // The queue opens on the work, not the archive.
      expect(adminSectionConfigs['approvals']!.defaultStatus, 'PENDING');
    });

    test('an order offers cancel while something has not left, and refund '
        'only when paid money is owed back', () {
      final actions = adminSectionConfigs['orders']!.actions;
      final cancel = actions.firstWhere((a) => a.id == 'cancel');
      final refund = actions.firstWhere((a) => a.id == 'refund');
      expect(cancel.permission, AppPermissions.orderManage);
      // Money leaving is the finance desk's call, not the operator's.
      expect(refund.permission, AppPermissions.financeWrite);

      final halfShipped = _record(
        raw: const {
          'id': 'o1',
          'payment_status': 'paid',
          'seller_orders': [
            {'status': 'in_transit'},
            {'status': 'preparing'},
          ],
        },
      );
      final onTheRoad = _record(
        raw: const {
          'id': 'o2',
          'payment_status': 'paid',
          'seller_orders': [
            {'status': 'in_transit'},
          ],
        },
      );
      final stuckRefund = _record(
        raw: const {
          'id': 'o3',
          'payment_status': 'paid',
          'seller_orders': [
            {'status': 'refund_pending'},
          ],
        },
      );
      final unpaidCancelled = _record(
        raw: const {
          'id': 'o4',
          'payment_status': 'pending',
          'seller_orders': [
            {'status': 'cancelled_by_seller'},
          ],
        },
      );

      expect(cancel.appliesTo(halfShipped), isTrue);
      expect(cancel.appliesTo(onTheRoad), isFalse);
      expect(refund.appliesTo(stuckRefund), isTrue);
      expect(refund.appliesTo(halfShipped), isFalse);
      // Nothing was paid, so nothing comes back.
      expect(refund.appliesTo(unpaidCancelled), isFalse);
    });

    test('offers suspend and restore to opposite rows, never both', () {
      final actions = adminSectionConfigs['users']!.actions;
      final suspend = actions.firstWhere((action) => action.id == 'suspend');
      final restore = actions.firstWhere((action) => action.id == 'restore');

      final live = _record(raw: const {'id': 'u1', 'is_disabled': false});
      final locked = _record(raw: const {'id': 'u2', 'is_disabled': true});

      expect(suspend.appliesTo(live), isTrue);
      expect(restore.appliesTo(live), isFalse);
      expect(suspend.appliesTo(locked), isFalse);
      expect(restore.appliesTo(locked), isTrue);
    });

    test('offers a settlement change only on a ledger entry', () {
      final ledgerAction = adminSectionConfigs['commissions']!.actions.first;

      // The commissions payload carries rules beside ledger entries; a rule has
      // no settlement status to move.
      expect(
        ledgerAction.appliesTo(
          _record(raw: const {'id': 'l1', 'kind': 'ledger', 'seller_id': 's1'}),
        ),
        isTrue,
      );
      expect(
        ledgerAction.appliesTo(
          _record(
            raw: const {'id': 'r1', 'kind': 'rule', 'name': 'Standard'},
          ),
        ),
        isFalse,
      );
    });
  });

  group('status labels', () {
    testWidgets('translate every token the console filters by', (tester) async {
      final l10n = await _arabic(tester);

      for (final config in adminSectionConfigs.values) {
        for (final token in config.statusFilters) {
          final label = adminStatusLabel(l10n, token);
          expect(
            label,
            isNot(equals(token)),
            reason: '$token is shown to an Arabic-speaking operator untranslated',
          );
        }
      }
    });

    testWidgets('fall back to a readable form for an unknown token', (
      tester,
    ) async {
      final l10n = await _arabic(tester);
      expect(adminStatusLabel(l10n, 'SOME_NEW_STATE'), 'Some New State');
    });
  });

  group('the moderation console', () {
    testWidgets('offers no action to an operator who cannot moderate', (
      tester,
    ) async {
      final repository = _RecordingAdminRepository();
      await _pumpSection(
        tester,
        repository: repository,
        permissions: const {AppPermissions.contentModerate},
        readOnly: true,
      );

      expect(find.byIcon(Icons.more_vert_rounded), findsNothing);
    });

    testWidgets('suspends several accounts with one form, one request each', (
      tester,
    ) async {
      final repository = _RecordingAdminRepository();
      await _pumpSection(
        tester,
        repository: repository,
        permissions: const {AppPermissions.userManage},
        section: 'users',
      );

      await tester.tap(find.byIcon(Icons.checklist_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('سلمى'));
      await tester.tap(find.text('ريم'));
      await tester.pumpAndSettle();

      // Restore is not offered: it fits neither of the two picked.
      expect(find.widgetWithText(OutlinedButton, 'استعادة الحساب'), findsNothing);
      await tester.tap(find.widgetWithIcon(OutlinedButton, Icons.block_outlined));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).last, 'Spam wave from one device');
      await tester.tap(find.text('تطبيق'));
      await tester.pumpAndSettle();

      expect(repository.userCalls.map((c) => c.$1), ['u1', 'u2']);
      for (final (_, payload) in repository.userCalls) {
        expect(payload['disabled'], isTrue);
        expect(payload['reason'], 'Spam wave from one device');
        // The cautious default: a suspension that ends on its own.
        expect(payload['disabled_for_days'], '1');
      }
      // The selection is over once the sweep is done.
      expect(find.byType(Checkbox), findsNothing);
    });

    testWidgets('the audit trail says whether it is whole, and offers its '
        'newest hash to keep', (tester) async {
      final repository = _RecordingAdminRepository();
      await _pumpSection(
        tester,
        repository: repository,
        permissions: const {AppPermissions.auditRead},
        section: 'audit',
      );

      // Filtered by severity, like every other queue.
      expect(find.text('حرج'), findsWidgets);

      await tester.tap(find.byIcon(Icons.verified_rounded));
      await tester.pumpAndSettle();
      expect(find.text('في تلاعب أو خلل بالسجل'), findsOneWidget);
      expect(find.text('أول سطر متعدَّل: رقم 42'), findsOneWidget);
      expect(find.text('a1b2c3'), findsOneWidget);
    });

    testWidgets('a setting shows what it was, and puts back the version '
        'chosen', (tester) async {
      final repository = _RecordingAdminRepository();
      await _pumpSection(
        tester,
        repository: repository,
        permissions: const {AppPermissions.authorizationManage},
        section: 'settings',
      );

      await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('السجل').last);
      await tester.pumpAndSettle();

      // Newest first; the current one cannot be "restored".
      expect(find.text('الحالية'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'إرجاع هالقيمة'), findsOneWidget);
      await tester.tap(find.widgetWithText(OutlinedButton, 'إرجاع هالقيمة'));
      await tester.pumpAndSettle();

      expect(repository.rollbacks.single.$2, 'v1');
      expect(find.text('الحالية'), findsNothing, reason: 'the sheet closes');
    });

    testWidgets('sends the decision the operator filled in', (tester) async {
      final repository = _RecordingAdminRepository();
      await _pumpSection(
        tester,
        repository: repository,
        permissions: const {AppPermissions.contentModerate},
      );

      await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('البتّ في الحالة').last);
      await tester.pumpAndSettle();

      // The form opens on the record's current status; the resolution note is
      // the field the API refuses the request without.
      await tester.enterText(find.byType(TextField).last, 'Removed the image');
      await tester.pumpAndSettle();
      await tester.tap(find.text('تطبيق'));
      await tester.pumpAndSettle();

      expect(repository.moderationCalls, hasLength(1));
      final (id, payload) = repository.moderationCalls.single;
      expect(id, 'case-1');
      expect(payload['resolution'], 'Removed the image');
      expect(payload['status'], isNotNull);
    });
  });
}

AdminRecord _record({required Map<String, dynamic> raw}) {
  return AdminRecord(
    id: raw['id'] as String? ?? '',
    title: 'record',
    subtitle: '',
    status: 'OPEN',
    metrics: const {},
    raw: raw,
  );
}

/// The console reaches for secure storage through the auth interceptor, which
/// has no implementation in a widget test.
void _stubPlatformChannels() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (call) async => call.method == 'readAll' ? <String, String>{} : null,
      );
}

Future<gen.AppLocalizations> _arabic(WidgetTester tester) {
  return gen.AppLocalizations.delegate.load(const Locale('ar'));
}

Future<void> _pumpSection(
  WidgetTester tester, {
  required _RecordingAdminRepository repository,
  required Set<String> permissions,
  bool readOnly = false,
  String section = 'moderation',
}) async {
  tester.view.physicalSize = const Size(1600, 2000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final config = adminSectionConfigs[section]!;

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        adminRepositoryProvider.overrideWithValue(repository),
        currentPermissionsProvider.overrideWithValue(
          // A read-only operator here means one who can open the section but
          // holds no write permission; the section's write permission is the
          // same key, so the read-only case is modelled by an empty set.
          readOnly ? const <String>{} : permissions,
        ),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        locale: const Locale('ar'),
        supportedLocales: L10nSetup.supportedLocales,
        localizationsDelegates: const [
          gen.AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(body: AdminSectionScreen(config: config)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Records what the console asked of the API instead of talking to one.
final class _RecordingAdminRepository implements AdminRepository {
  final moderationCalls = <(String, Map<String, dynamic>)>[];
  final userCalls = <(String, Map<String, dynamic>)>[];

  /// The users section: three accounts, one already suspended.
  static const _accounts = [
    AdminRecord(
      id: 'u1',
      title: 'سلمى',
      subtitle: '',
      status: 'customer',
      metrics: {},
      raw: {'id': 'u1', 'role': 'customer', 'is_disabled': false},
    ),
    AdminRecord(
      id: 'u2',
      title: 'ريم',
      subtitle: '',
      status: 'customer',
      metrics: {},
      raw: {'id': 'u2', 'role': 'customer', 'is_disabled': false},
    ),
    AdminRecord(
      id: 'u3',
      title: 'هند',
      subtitle: '',
      status: 'customer',
      metrics: {},
      raw: {'id': 'u3', 'role': 'customer', 'is_disabled': true},
    ),
  ];

  @override
  Future<Result<AdminConsoleSection>> getSection({
    required String key,
    required String title,
    required String endpoint,
    int page = 1,
    int limit = 25,
    String? query,
    String? status,
  }) async => Success(
    AdminConsoleSection(
      key: key,
      title: title,
      total: key == 'users' ? _accounts.length : 1,
      records: key == 'users' ? _accounts : const [
        AdminRecord(
          id: 'case-1',
          title: 'صورة مخالفة',
          subtitle: 'منشور · دمشق',
          status: 'OPEN',
          metrics: {},
          raw: {'id': 'case-1', 'status': 'OPEN', 'target_type': 'post'},
        ),
      ],
    ),
  );

  @override
  Future<Result<void>> updateModerationCase(
    String id,
    Map<String, dynamic> payload,
  ) async {
    moderationCalls.add((id, payload));
    return const Success(null);
  }

  @override
  Future<Result<AdminStatsEntity>> getStats() async =>
      const Error<AdminStatsEntity>(ValidationFailure('not used'));

  @override
  Future<Result<AnalyticsDashboardEntity>> getAnalyticsDashboard({
    DateTime? start,
    DateTime? end,
  }) async =>
      const Error<AnalyticsDashboardEntity>(ValidationFailure('not used'));

  @override
  Future<Result<void>> createNotificationCampaign(
    Map<String, dynamic> payload,
  ) async => const Success(null);

  @override
  Future<Result<void>> cancelOrder(
    String id,
    Map<String, dynamic> payload,
  ) async => const Success(null);

  @override
  Future<Result<List<AdminSettingVersion>>> settingHistory(String key) async =>
      Success([
        AdminSettingVersion(
          id: 'v2',
          value: const {'rate': 99},
          sensitive: false,
          changedByName: 'ريم',
          restoredFrom: null,
          current: true,
          createdAt: DateTime(2026, 11, 12),
        ),
        AdminSettingVersion(
          id: 'v1',
          value: const {'rate': 10},
          sensitive: false,
          changedByName: 'سلمى',
          restoredFrom: null,
          current: false,
          createdAt: DateTime(2026, 11, 1),
        ),
      ]);

  @override
  Future<Result<bool>> rollbackSetting(String key, String versionId) async {
    rollbacks.add((key, versionId));
    return const Success(false);
  }

  final rollbacks = <(String, String)>[];

  @override
  Future<Result<AdminAuditVerdict>> verifyAuditChain() async => const Success(
    AdminAuditVerdict(
      intact: false,
      lines: 120,
      pruned: 3,
      unchained: 0,
      headHash: 'a1b2c3',
      headSeq: '120',
      alteredAt: '42',
      brokenAt: null,
      unexplainedRemovalAt: null,
    ),
  );

  @override
  Future<Result<AdminExportFile>> exportAuditLogs({
    String? query,
    String? severity,
  }) async => const Success(AdminExportFile(bytes: [], filename: 'a.csv'));

  @override
  Future<Result<List<AdminSearchHit>>> search(String query) async =>
      const Success(<AdminSearchHit>[]);

  @override
  Future<Result<void>> refundOrder(String id) async => const Success(null);

  @override
  Future<Result<void>> decideApproval(
    String id, {
    required bool approve,
    String? note,
  }) async => const Success(null);

  @override
  Future<Result<int>> getCampaignAudience(String campaignId) async =>
      const Success(0);

  @override
  Future<Result<void>> runNotificationCampaign(String campaignId) async =>
      const Success(null);

  @override
  Future<Result<bool>> updateUser(
    String id,
    Map<String, dynamic> payload,
  ) async {
    userCalls.add((id, payload));
    return const Success(false);
  }

  @override
  Future<Result<void>> updateProduct(
    String id,
    Map<String, dynamic> payload,
  ) async => const Success(null);

  @override
  Future<Result<void>> updateSupportTicket(
    String id,
    Map<String, dynamic> payload,
  ) async => const Success(null);

  @override
  Future<Result<void>> updateReport(
    String id,
    Map<String, dynamic> payload,
  ) async => const Success(null);

  @override
  Future<Result<void>> createCommissionRule(
    Map<String, dynamic> payload,
  ) async => const Success(null);

  @override
  Future<Result<bool>> updateCommissionLedger(
    String id,
    Map<String, dynamic> payload,
  ) async => const Success(false);

  @override
  Future<Result<bool>> upsertSystemSetting(
    Map<String, dynamic> payload,
  ) async => const Success(false);

  @override
  Future<Result<Map<String, dynamic>>> getSellerApplication(String id) async =>
      const Success(<String, dynamic>{});

  @override
  Future<Result<void>> reviewSellerApplication(
    String id,
    Map<String, dynamic> payload,
  ) async => const Success(null);

  @override
  Future<Result<void>> decideAccountVerification(
    String id,
    Map<String, dynamic> payload,
  ) async => const Success(null);
}
