// Behaviour of the seller home's bench that a screenshot would not catch:
// a task told twice, a task with nowhere to go, two health scores for one
// shop, a stage name broken over two lines, and a chart whose day names sat
// under the wrong points.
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
import 'package:ohara/features/seller_intelligence/domain/entities/intelligence.dart';
import 'package:ohara/features/seller_intelligence/presentation/providers/intelligence_providers.dart';
import 'package:ohara/l10n/app_localizations.dart' as gen;

import 'fixtures/seller_dashboard_mock_datasource.dart';

Widget _bench(Widget child, {SellerHealth? health}) => ProviderScope(
  overrides: [
    sellerDashboardDataSourceProvider.overrideWithValue(
      const SellerDashboardMockDataSource(),
    ),
    // Live health deliberately differs from the dashboard mock's 94, so a
    // widget reading the wrong source shows the wrong number.
    sellerHealthProvider.overrideWith(
      (ref) async => health ?? _health(score: 81, band: HealthBand.strong),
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

SellerHealth _health({required double score, required HealthBand band}) {
  HealthDimension dim(String key, double value) => HealthDimension(
    key: key,
    label: key,
    blurb: '',
    score: value,
    weight: 0.2,
    evidence: 1,
    sample: 20,
    value: value,
    counted: true,
  );
  return SellerHealth(
    score: score,
    band: band,
    bandLabel: '',
    isProvisional: band.isProvisional,
    confidence: band.isProvisional ? 0.2 : 0.9,
    momentum: 0,
    windowDays: 90,
    dimensions: [
      dim('reliability', 77),
      dim('responsiveness', 64),
      dim('satisfaction', 88),
    ],
    advice: const [],
    facts: const {},
  );
}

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

/// The app's own faces. Widths depend on them — the test font draws every
/// glyph as a square, far wider than Cairo, and would wrap labels that fit.
Future<void> _loadFonts() async {
  for (final entry in const {
    'Cairo': 'assets/fonts/Cairo-VariableFont.ttf',
    'PlayfairDisplay': 'assets/fonts/PlayfairDisplay-VariableFont.ttf',
  }.entries) {
    final loader = FontLoader(entry.key)
      ..addFont(
        File(entry.value).readAsBytes().then((b) => ByteData.view(b.buffer)),
      );
    await loader.load();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    _stubPlatformChannels();
    await _loadFonts();
  });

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

  testWidgets('the gauge shows the live health score, in the shared words', (
    tester,
  ) async {
    await tester.pumpWidget(_bench(const SellerStoreScoreWidget()));
    await _settle(tester);

    // 81 and «قوية» from Seller Intelligence — not the dashboard's 94, and
    // not a grade word of its own.
    expect(find.text('81'), findsOneWidget);
    expect(find.text('94'), findsNothing);
    expect(find.text('قوية'), findsOneWidget);
    expect(find.text('Excellent'), findsNothing);
    // The bars are the same dimensions the health page measures.
    expect(find.text('77'), findsOneWidget);
    expect(find.text('64'), findsOneWidget);
  });

  testWidgets('a provisional shop is not given a verdict', (tester) async {
    await tester.pumpWidget(
      _bench(
        const SellerStoreScoreWidget(),
        health: _health(score: 70, band: HealthBand.building),
      ),
    );
    await _settle(tester);

    expect(find.text('70'), findsNothing);
    expect(find.text('—'), findsOneWidget);
    expect(find.text('لسّا عم نتعرّف عليكِ'), findsOneWidget);
  });

  testWidgets('every stage name on the order path sits on one line', (
    tester,
  ) async {
    await tester.pumpWidget(_bench(const BenchOrderPath()));
    await _settle(tester);

    final oneLine = tester.getSize(find.text('جديدة')).height;
    expect(tester.getSize(find.text('جاهزة للشحن')).height, oneLine);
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
