// «قسّطيها» on the phone: reading the server's quote and plan, and the three
// places they are shown — the checkout choice, the product teaser and the
// plan card.
//
//   flutter test test/installments_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/app_localizations.dart';
import 'package:ohara/core/shared/value_objects/money.dart';
import 'package:ohara/features/installments/data/datasources/installments_remote_datasource.dart';
import 'package:ohara/features/installments/domain/entities/installment.dart';
import 'package:ohara/features/installments/presentation/providers/installments_providers.dart';
import 'package:ohara/features/installments/presentation/widgets/installment_choice_card.dart';
import 'package:ohara/features/installments/presentation/widgets/installment_plan_card.dart';
import 'package:ohara/l10n/app_localizations.dart' as gen;

Map<String, dynamic> _money(String amount) => {
  'amount': amount,
  'currency': 'SYP',
};

final _quoteWire = <String, dynamic>{
  'eligible': true,
  'reason': null,
  'reason_code': null,
  'tier': 'standard',
  'max_total': _money('1950000'),
  'plans': [
    for (final count in [2, 3])
      {
        'count': count,
        'interval_days': 30,
        'total': _money('1000000.0000'),
        'down_payment': _money('400000.0000'),
        'financed': _money('600000.0000'),
        'installments': [
          for (var i = 0; i < count; i++) _money('${600000 ~/ count}.0000'),
        ],
      },
  ],
};

final _planWire = <String, dynamic>{
  'id': 'plan-1',
  'order_id': 'order-1',
  'order_number': 'ORD-2026-0042',
  'status': 'active',
  'total': _money('1000000'),
  'down_payment': _money('400000'),
  'financed': _money('600000'),
  'paid_installments': _money('200000'),
  'outstanding': _money('400000'),
  'installment_count': 3,
  'interval_days': 30,
  'next_installment_id': 'i2',
  'next_due_at': '2026-12-31T10:00:00.000Z',
  'created_at': '2026-11-01T10:00:00.000Z',
  'installments': [
    {
      'id': 'i1',
      'sequence': 1,
      'amount': _money('200000'),
      'status': 'paid',
      'due_at': '2026-12-01T10:00:00.000Z',
      'paid_at': '2026-11-30T10:00:00.000Z',
      'overdue': false,
    },
    {
      'id': 'i2',
      'sequence': 2,
      'amount': _money('200000'),
      'status': 'due',
      'due_at': '2026-12-31T10:00:00.000Z',
      'overdue': true,
      'rejection_reason': 'رقم الحوالة غير موجود',
    },
    {
      'id': 'i3',
      'sequence': 3,
      'amount': _money('200000'),
      'status': 'due',
      'due_at': '2027-01-30T10:00:00.000Z',
      'overdue': false,
    },
  ],
};

const _total = Money(raw: '1000000', currency: Currency.syp);

Widget _host(Widget child, {InstallmentQuote? quote}) {
  return ProviderScope(
    overrides: [
      installmentQuoteProvider.overrideWith(
        (ref, total) async => quote ?? installmentQuoteFromJson(_quoteWire),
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
      home: Scaffold(
        body: Padding(
          padding: DsSpacing.paddingLg,
          child: SingleChildScrollView(child: child),
        ),
      ),
    ),
  );
}

void main() {
  group('reading the wire', () {
    test('a quote keeps every option and its figures verbatim', () {
      final quote = installmentQuoteFromJson(_quoteWire);
      expect(quote.eligible, isTrue);
      expect(quote.options.map((o) => o.count), [2, 3]);
      expect(quote.longest!.count, 3);
      expect(quote.longest!.monthly.raw, '200000.0000');
      expect(quote.longest!.downPayment.raw, '400000.0000');
    });

    test('a guest quote asks her to sign in', () {
      final quote = installmentQuoteFromJson({
        'eligible': false,
        'reason': 'سجّلي الدخول حتى تقدري تقسّطي طلبك.',
        'reason_code': 'GUEST',
        'plans': <dynamic>[],
      });
      expect(quote.eligible, isFalse);
      expect(quote.needsSignIn, isTrue);
      expect(quote.longest, isNull);
    });

    test('a plan reads its schedule, next instalment and progress', () {
      final plan = installmentPlanFromJson(_planWire);
      expect(plan.status, InstallmentPlanStatus.active);
      expect(plan.installments, hasLength(3));
      expect(plan.paidCount, 1);
      expect(plan.next!.id, 'i2');
      expect(plan.hasOverdue, isTrue);
      // Down payment + one of three instalments = two of four steps.
      expect(plan.progress, closeTo(0.5, 1e-9));
      expect(plan.installments[1].rejectionReason, isNotNull);
      expect(plan.installments[1].isPayable, isTrue);
      expect(plan.installments[0].isPayable, isFalse);
    });

    test('unknown statuses fall back safely', () {
      expect(InstallmentPlanStatus.fromWire('something'), InstallmentPlanStatus.active);
      expect(InstallmentStatus.fromWire(null), InstallmentStatus.due);
    });
  });

  group('checkout choice', () {
    testWidgets('offers pay-in-full and each count; picking one shows the split', (
      tester,
    ) async {
      InstallmentOption? picked;
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (context, setState) => InstallmentChoiceCard(
              total: _total,
              selectedCount: picked?.count,
              onChanged: (option) => setState(() => picked = option),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ادفعي المبلغ كامل'), findsOneWidget);
      expect(find.text('قسطين'), findsOneWidget);
      expect(find.text('3 أقساط'), findsOneWidget);

      await tester.tap(find.text('3 أقساط'));
      await tester.pumpAndSettle();
      expect(picked?.count, 3);
      expect(find.textContaining('الدفعة الأولى اليوم'), findsOneWidget);
      expect(find.textContaining('شهرياً'), findsOneWidget);
    });

    testWidgets('a customer who cannot act on the reason sees nothing', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          InstallmentChoiceCard(
            total: _total,
            selectedCount: null,
            onChanged: (_) {},
          ),
          quote: const InstallmentQuote(
            eligible: false,
            options: [],
            reasonCode: 'NOT_ENOUGH_HISTORY',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DsChip), findsNothing);
      expect(find.text('قسّطيها'), findsNothing);
    });
  });

  testWidgets('the product teaser names the monthly figure', (tester) async {
    await tester.pumpWidget(_host(const InstallmentTeaser(price: _total)));
    await tester.pumpAndSettle();
    expect(find.textContaining('أو قسّطيها'), findsOneWidget);
    expect(find.textContaining('200,000'), findsOneWidget);
  });

  testWidgets('the plan card leads with what is left and warns when late', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(InstallmentPlanCard(plan: installmentPlanFromJson(_planWire))),
    );
    await tester.pumpAndSettle();
    expect(find.text('المتبقي'), findsOneWidget);
    expect(find.textContaining('400,000'), findsOneWidget);
    expect(find.text('عندكِ قسط متأخر'), findsOneWidget);
    expect(find.text('1 من 3'), findsOneWidget);
  });
}
