// «أطلقيها»: a product worth launching becomes a scheduled drop, with its
// invitations built, from one sheet.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/app_localizations.dart';
import 'package:ohara/core/result/result.dart';
import 'package:ohara/features/market/domain/entities/market.dart';
import 'package:ohara/features/market/domain/repositories/market_repository.dart';
import 'package:ohara/features/market/presentation/providers/market_providers.dart';
import 'package:ohara/features/market/presentation/screens/seller_market_screen.dart';
import 'package:ohara/features/market/presentation/widgets/launch_drop_sheet.dart';
import 'package:ohara/l10n/app_localizations.dart' as gen;

void main() {
  group('when a drop opens', () {
    final now = DateTime(2026, 11, 13, 10, 7);

    test('on the next quarter hour, so «within the hour» does not read 11:07', () {
      final times = dropTimes(
        DropAudienceChoice.everyone,
        DropStartChoice.soon,
        now,
      );
      expect(times.startsAt, DateTime(2026, 11, 13, 11, 15));
      expect(times.earlyAccessAt, isNull);
    });

    test('early access is a day ahead, but never in the past', () {
      final tomorrow = dropTimes(
        DropAudienceChoice.earlyAccess,
        DropStartChoice.tomorrow,
        now,
      );
      expect(
        tomorrow.startsAt.difference(tomorrow.earlyAccessAt!),
        dropEarlyAccessLead,
      );

      final soon = dropTimes(
        DropAudienceChoice.earlyAccess,
        DropStartChoice.soon,
        now,
      );
      expect(soon.earlyAccessAt, now);
    });
  });

  testWidgets('launching creates it, invites its audience, and schedules it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final repository = _RecordingMarket();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [marketRepositoryProvider.overrideWithValue(repository)],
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
          home: const SellerMarketScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('فستان سهرة مطرّز'));
    await tester.pumpAndSettle();
    expect(find.text('إطلاق جديد'), findsOneWidget);

    await tester.tap(find.text('بالدعوة فقط'));
    await tester.pump();
    await tester.tap(find.widgetWithText(DsButton, 'أطلقيها'));
    await tester.pumpAndSettle();

    expect(repository.calls, ['create', 'audience', 'status:SCHEDULED']);
    expect(repository.audience, 'INVITE_ONLY');
    expect(repository.productIds, ['p-1']);
    // She is told what happened, with the number.
    expect(find.textContaining('42'), findsOneWidget);
  });
}

final _drop = Drop(
  id: 'd-1',
  title: 'فستان سهرة مطرّز',
  status: 'DRAFT',
  audience: 'INVITE_ONLY',
  startsAt: DateTime(2026, 11, 14),
  products: const [],
);

final class _RecordingMarket extends Fake implements MarketRepository {
  final calls = <String>[];
  String? audience;
  List<String>? productIds;

  @override
  Future<Result<List<MarketOpportunity>>> sellerOpportunities({
    int? limit,
  }) async => const Success([]);

  @override
  Future<Result<List<DropCandidate>>> dropCandidates({int? limit}) async =>
      const Success([
        DropCandidate(
          productId: 'p-1',
          title: 'فستان سهرة مطرّز',
          potential: 82,
          demandScore: 74,
          stockUnits: 12,
          findings: [],
        ),
      ]);

  @override
  Future<Result<List<Drop>>> sellerDrops() async => const Success([]);

  @override
  Future<Result<Drop>> createDrop({
    required String title,
    required String audience,
    required DateTime startsAt,
    required List<String> productIds,
    DateTime? earlyAccessAt,
    DateTime? endsAt,
    String? note,
  }) async {
    calls.add('create');
    this.audience = audience;
    this.productIds = productIds;
    return Success(_drop);
  }

  @override
  Future<Result<int>> buildDropAudience(String dropId, {int? limit}) async {
    calls.add('audience');
    return const Success(42);
  }

  @override
  Future<Result<Drop>> setDropStatus(String dropId, String status) async {
    calls.add('status:$status');
    return Success(_drop);
  }
}
