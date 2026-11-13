import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ohara/core/auth/app_permissions.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/router/route_paths.dart';
import 'package:ohara/core/shared/entities/user.dart';
import 'package:ohara/features/admin/domain/entities/admin_console_entity.dart';
import 'package:ohara/features/admin/presentation/widgets/admin_jump_palette.dart';
import 'package:ohara/l10n/app_localizations.dart';

void main() {
  group('adminJumpDestinations', () {
    final l10n = lookupAppLocalizations(const Locale('ar'));

    test('offers only the doors this operator holds a key to', () {
      final destinations = adminJumpDestinations(
        const {AppPermissions.supportRead},
        l10n,
      );
      final paths = destinations.map((d) => d.path).toSet();
      expect(paths, contains(RoutePaths.adminSupport));
      expect(paths, isNot(contains(RoutePaths.adminFinancials)));
    });

    test('a room the server keeps by role is not offered to other roles', () {
      // `/admin/value/*` admits SUPER_ADMIN and ADMIN. Finance holds
      // `analytics:read`, which used to be enough to be shown the door.
      const held = {AppPermissions.analyticsRead};
      final finance = adminJumpDestinations(
        held,
        l10n,
        role: UserRole.financeAdmin,
      ).map((d) => d.path);
      final admin = adminJumpDestinations(
        held,
        l10n,
        role: UserRole.admin,
      ).map((d) => d.path);

      expect(finance, isNot(contains(RoutePaths.adminValue)));
      expect(finance, contains(RoutePaths.adminAnalytics));
      expect(admin, contains(RoutePaths.adminValue));
    });

    test('a record found by search opens its section already searching for it', () {
      final destinations = adminSearchDestinations(const [
        AdminSearchHit(
          section: 'support',
          id: 't1',
          title: 'طلبي ما وصل',
          subtitle: 'سلمى · open',
          query: '+963944123456',
        ),
        // A section this build does not route is dropped, not sent nowhere.
        AdminSearchHit(
          section: 'ledger',
          id: 'x',
          title: 'x',
          subtitle: null,
          query: 'x',
        ),
      ]);

      expect(destinations, hasLength(1));
      final uri = Uri.parse(destinations.single.path);
      expect(uri.path, RoutePaths.adminSupport);
      expect(uri.queryParameters['q'], '+963944123456');
      expect(destinations.single.subtitle, 'سلمى · open');
    });

    test('an unknown permission set offers every destination', () {
      final all = adminJumpDestinations(const {}, l10n);
      expect(all.map((d) => d.path), contains(RoutePaths.adminFinancials));
    });
  });

  testWidgets('typing a section without its hamza still finds it, and Enter '
      'goes there', (tester) async {
    String? arrived;
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAdminJumpPalette(context, const [
                  AdminJumpDestination(
                    label: 'الإشراف',
                    icon: Icons.gavel_rounded,
                    path: '/moderation',
                  ),
                  AdminJumpDestination(
                    label: 'المالية',
                    icon: Icons.account_balance_rounded,
                    path: '/finance',
                    alias: 'Finance',
                  ),
                ]),
                child: const Text('open'),
              ),
            ),
          ),
        ),
        for (final path in ['/moderation', '/finance'])
          GoRoute(
            path: path,
            builder: (_, _) {
              arrived = path;
              return const SizedBox.shrink();
            },
          ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        theme: AppTheme.light,
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'الاشراف');
    await tester.pumpAndSettle();
    expect(find.text('المالية'), findsNothing);

    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();
    expect(arrived, '/moderation');
  });

  testWidgets('a number that names no section is searched for, and Enter '
      'opens the record it found', (tester) async {
    String? arrived;
    final asked = <String>[];
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAdminJumpPalette(
                  context,
                  const [
                    AdminJumpDestination(
                      label: 'الدعم',
                      icon: Icons.support_agent_rounded,
                      path: '/support',
                    ),
                  ],
                  search: (query) async {
                    asked.add(query);
                    return adminSearchDestinations(const [
                      AdminSearchHit(
                        section: 'support',
                        id: 't1',
                        title: 'طلبي ما وصل',
                        subtitle: 'سلمى',
                        query: '+963944123456',
                      ),
                    ]);
                  },
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: RoutePaths.adminSupport,
          builder: (_, state) {
            arrived = state.uri.toString();
            return const SizedBox.shrink();
          },
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        theme: AppTheme.light,
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // Two characters is a section name being typed; nothing is asked yet.
    await tester.enterText(find.byType(TextField), '09');
    await tester.pump(const Duration(milliseconds: 400));
    expect(asked, isEmpty);

    await tester.enterText(find.byType(TextField), '0944');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(asked, ['0944']);
    expect(find.text('طلبي ما وصل'), findsOneWidget);

    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();
    expect(arrived, '${RoutePaths.adminSupport}?q=%2B963944123456');
  });
}
