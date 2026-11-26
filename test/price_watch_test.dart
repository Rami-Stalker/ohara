// «سجل السعر» and price alerts on the phone.
//
//   flutter test test/price_watch_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/app_localizations.dart';
import 'package:ohara/core/shared/value_objects/money.dart';
import 'package:ohara/features/price_watch/data/price_watch_remote_datasource.dart';
import 'package:ohara/features/price_watch/presentation/price_watch_providers.dart';
import 'package:ohara/features/price_watch/presentation/widgets/price_history_card.dart';
import 'package:ohara/l10n/app_localizations.dart' as gen;

Map<String, dynamic> _m(int amount) => {'amount': '$amount.0000', 'currency': 'SYP'};

final _wire = <String, dynamic>{
  'currency': 'SYP',
  'days': 30,
  'current': _m(250000),
  'lowest': _m(250000),
  'highest': _m(320000),
  'is_lowest': true,
  'below_high_percent': 22,
  'days_tracked': 9,
  'suggested_targets': [_m(237000), _m(225000), _m(200000)],
  'points': [
    for (var day = 1; day <= 9; day++)
      {'day': '2026-11-0$day', 'low': _m(330000 - day * 9000), 'high': _m(330000)},
  ],
};

Widget _host(Widget child, {PriceHistory? history, List<PriceAlert> alerts = const []}) =>
    ProviderScope(
      overrides: [
        priceHistoryProvider.overrideWith((ref, id) async => history),
        priceAlertsProvider.overrideWith((ref) async => alerts),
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
        home: Scaffold(body: Padding(padding: DsSpacing.paddingLg, child: child)),
      ),
    );

void main() {
  test('the history reads its points, badge and suggestions', () {
    final history = priceHistoryFromJson(_wire);
    expect(history.points, hasLength(9));
    expect(history.hasChart, isTrue);
    expect(history.isLowest, isTrue);
    expect(history.current?.raw, '250000.0000');
    expect(history.suggestedTargets.map((m) => m.approximateValue), [237000, 225000, 200000]);
  });

  test('an alert reads back; a malformed one is skipped', () {
    final alert = priceAlertFromJson({
      'product_id': 'p1',
      'title': 'فستان',
      'target': _m(200000),
      'current': _m(250000),
      'triggered': false,
    })!;
    expect(alert.target.approximateValue, 200000);
    expect(priceAlertFromJson({'title': 'x'}), isNull);
  });

  testWidgets('the card shows the badge, the range and the bell', (tester) async {
    await tester.pumpWidget(
      _host(const PriceHistoryCard(productId: 'p1'), history: priceHistoryFromJson(_wire)),
    );
    await tester.pumpAndSettle();
    expect(find.text('سجل السعر'), findsOneWidget);
    expect(find.text('أقل سعر خلال 30 يوم'), findsOneWidget);
    expect(find.byType(CustomPaint), findsWidgets);
    expect(find.text('نبّهيني إذا نزل السعر'), findsOneWidget);
  });

  testWidgets('an armed alert replaces the bell with its target', (tester) async {
    await tester.pumpWidget(
      _host(
        const PriceHistoryCard(productId: 'p1'),
        history: priceHistoryFromJson(_wire),
        alerts: const [
          PriceAlert(
            productId: 'p1',
            title: 'فستان',
            target: Money(raw: '200000', currency: Currency.syp),
            triggered: false,
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('رح نبّهكِ عند'), findsOneWidget);
  });

  testWidgets('no price, no card', (tester) async {
    await tester.pumpWidget(_host(const PriceHistoryCard(productId: 'p1')));
    await tester.pumpAndSettle();
    expect(find.byType(SurfaceCard), findsNothing);
  });
}
