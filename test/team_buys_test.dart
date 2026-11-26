// «اشتري مع صديقاتك» on the phone.
//
//   flutter test test/team_buys_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/app_localizations.dart';
import 'package:ohara/core/shared/services/share_links.dart';
import 'package:ohara/features/team_buys/data/team_buys_remote_datasource.dart';
import 'package:ohara/features/team_buys/presentation/team_buys_providers.dart';
import 'package:ohara/features/team_buys/presentation/widgets/team_buy_card.dart';
import 'package:ohara/l10n/app_localizations.dart' as gen;

Map<String, dynamic> _m(int amount) => {'amount': '$amount', 'currency': 'SYP'};

Map<String, dynamic> _team({
  String status = 'open',
  int taken = 1,
  bool member = false,
  String? unlockedUntil,
}) => {
  'code': 'abc123XY',
  'status': status,
  'size': 3,
  'seats_taken': taken,
  'expires_at': DateTime.now().add(const Duration(hours: 20)).toUtc().toIso8601String(),
  'unlocked_until': unlockedUntil,
  'product': {'id': 'p1', 'title': 'حقيبة جلد', 'image': null},
  'price': _m(200000),
  'team_price': _m(150000),
  'members': [
    for (var i = 0; i < taken; i++) {'name': 'ريم', 'image': null, 'is_leader': i == 0},
  ],
  'is_member': member,
  'used': false,
};

ProductTeams _page({List<Map<String, dynamic>> open = const [], List<Map<String, dynamic>> mine = const []}) =>
    productTeamsFromJson({
      'offers': [
        {'offer_id': 'o1', 'price': _m(200000), 'team_price': _m(150000), 'team_size': 3},
      ],
      'teams': open,
      'mine': mine,
    });

Widget _host(ProductTeams page) => ProviderScope(
  overrides: [productTeamsProvider.overrideWith((ref, id) async => page)],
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
    home: const Scaffold(body: TeamBuyCard(productId: 'p1')),
  ),
);

void main() {
  test('a team reads its seats, price and unlock', () {
    final team = teamFromJson(
      _team(
        status: 'complete',
        taken: 3,
        member: true,
        unlockedUntil: DateTime.now().add(const Duration(hours: 40)).toUtc().toIso8601String(),
      ),
    )!;
    expect(team.seatsLeft, 0);
    expect(team.unlockedForMe, isTrue);
    expect(_page().offers.single.savingPercent, 25);
  });

  test('a team link opens the team screen', () {
    expect(ShareLinks.routeFor(Uri.parse('https://reem.shop/team/abc123XY')), '/team/abc123XY');
    expect(ShareLinks.team('abc123XY'), endsWith('/team/abc123XY'));
  });

  testWidgets('no team yet: the pitch and a start button', (tester) async {
    await tester.pumpWidget(_host(_page()));
    await tester.pumpAndSettle();
    expect(find.text('اشتري مع صديقاتك'), findsOneWidget);
    expect(find.text('وفّري 25%'), findsOneWidget);
    expect(find.text('ابدئي فريق وابعتيه'), findsOneWidget);
  });

  testWidgets('an open team offers to join', (tester) async {
    await tester.pumpWidget(_host(_page(open: [_team()])));
    await tester.pumpAndSettle();
    expect(find.text('انضمّي للفريق'), findsOneWidget);
    expect(find.textContaining('باقي 2'), findsOneWidget);
  });

  testWidgets('her unlocked price is announced instead', (tester) async {
    final until = DateTime.now().add(const Duration(hours: 40)).toUtc().toIso8601String();
    await tester.pumpWidget(
      _host(_page(mine: [_team(status: 'complete', taken: 3, member: true, unlockedUntil: until)])),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('اكتمل الفريق'), findsOneWidget);
    expect(find.text('انضمّي للفريق'), findsNothing);
  });
}
