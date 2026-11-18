// Behaviour of the seller home's bench that a screenshot would not catch:
// a task told twice, a task with nowhere to go, an English word under an
// Arabic gauge, and a chart whose day names sat under the wrong points.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/app_localizations.dart';
import 'package:ohara/features/seller_dashboard/domain/entities/seller_chart_data.dart';
import 'package:ohara/features/seller_dashboard/presentation/providers/seller_dashboard_provider.dart';
import 'package:ohara/features/seller_dashboard/presentation/widgets/seller_bench.dart';
import 'package:ohara/features/seller_dashboard/presentation/widgets/seller_store_score_widget.dart';
import 'package:ohara/l10n/app_localizations.dart' as gen;

import 'fixtures/seller_dashboard_mock_datasource.dart';

Widget _bench(Widget child) => ProviderScope(
  overrides: [
    sellerDashboardDataSourceProvider.overrideWithValue(
      const SellerDashboardMockDataSource(),
    ),
  ],
  child: MaterialApp(
    theme: AppTheme.light,
    locale: const Locale('ar'),
    supportedLocales: L10nSetup.supportedLocales,
    localizationsDelegates: const [
      gen.AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: Scaffold(body: SingleChildScrollView(child: child)),
  ),
);

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The plugins the dashboard reaches for that have no test implementation —
/// an unanswered channel call leaves its future pending and the test waits
/// on it for ever.
void _stubPlatformChannels() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (call) async => Directory.systemTemp.createTempSync('reem_test').path,
  );
  messenger.setMockMethodCallHandler(
    const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
    (call) async => call.method == 'readAll' ? <String, String>{} : null,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_stubPlatformChannels);

  setUp(() {
    final view = TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.physicalSize = const Size(1170, 4000);
    view.devicePixelRatio = 3.0;
  });
  tearDown(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher.views.first.reset();
  });

  testWidgets('ready parcels are one task, not the same task twice', (
    tester,
  ) async {
    await tester.pumpWidget(_bench(const BenchFirstThing()));
    await _settle(tester);

    // The bench's own line for the five ready orders…
    expect(find.text('5 طلبات جاهزة للشحن'), findsOneWidget);
    // …and the server's task saying the same is dropped.
    expect(find.text('اشحني 5 طلبات جاهزة'), findsNothing);
  });

  testWidgets('a task from the server leads somewhere', (tester) async {
    await tester.pumpWidget(_bench(const BenchFirstThing()));
    await _settle(tester);

    for (final title in ['ردّي على 5 رسائل', 'راجعي 3 طلبات إرجاع']) {
      expect(
        find.ancestor(of: find.text(title), matching: find.byType(InkWell)),
        findsOneWidget,
        reason: '«$title» should be tappable',
      );
    }
  });

  testWidgets('the store grade is named in her language', (tester) async {
    await tester.pumpWidget(_bench(const SellerStoreScoreWidget()));
    await _settle(tester);

    expect(find.text('Excellent'), findsNothing);
    expect(find.text('ممتاز'), findsOneWidget);
  });

  testWidgets('chart labels run in the same order as its points', (
    tester,
  ) async {
    await tester.pumpWidget(_bench(const BenchSalesRhythm()));
    await _settle(tester);

    final data = (await tester.runAsync(
      () => const SellerDashboardMockDataSource().getDashboard(),
    ))!;
    final points = data.charts[ChartPeriod.weekly]!.revenuePoints;
    final first = tester.getCenter(find.text(points.first.label).last);
    final last = tester.getCenter(find.text(points.last.label).last);

    // The painter draws time left to right; in Arabic the labels used to
    // lay out right to left, putting the first day under the latest pearl.
    expect(first.dx, lessThan(last.dx));
    // And the shape carries a figure she can read.
    expect(find.textContaining('بهالفترة'), findsOneWidget);
  });
}
