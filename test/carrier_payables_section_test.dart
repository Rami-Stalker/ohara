// Drives the finance console's carrier payables section end to end.
//
//   flutter test test/carrier_payables_section_test.dart
//
// Also writes build/visual/carrier_payables*.png for a look at the design.
import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/errors/failure.dart';
import 'package:ohara/core/localization/app_localizations.dart';
import 'package:ohara/core/result/result.dart';
import 'package:ohara/core/shared/value_objects/money.dart';
import 'package:ohara/features/admin_finance/domain/entities/carrier_payable.dart';
import 'package:ohara/features/admin_finance/domain/entities/finance_overview.dart';
import 'package:ohara/features/admin_finance/domain/entities/pending_transfer.dart';
import 'package:ohara/features/admin_finance/domain/repositories/admin_finance_repository.dart';
import 'package:ohara/features/admin_finance/presentation/providers/admin_finance_provider.dart';
import 'package:ohara/features/admin_finance/presentation/widgets/carrier_payables_section.dart';
import 'package:ohara/l10n/app_localizations.dart' as gen;

final _captureKey = GlobalKey();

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

Money _syp(String amount) => Money(raw: amount, currency: Currency.syp);

/// Owed 30,000 and holding 20,000 of ours: the carrier can keep at most
/// 20,000 by offset, and be paid up to 30,000 in cash.
const _carrier = CarrierPayable(
  courierId: 'c1',
  name: 'توصيل الشام',
  phone: '+963944000001',
  feesOwed: Money(raw: '30000.0000', currency: Currency.syp),
  cashHeld: Money(raw: '20000.0000', currency: Currency.syp),
  netPosition: Money(raw: '-10000.0000', currency: Currency.syp),
);

class _Payment {
  const _Payment(this.courierId, this.amount, this.method, this.reference);

  final String courierId;
  final Money amount;
  final CarrierPaymentMethod method;
  final String reference;
}

class _FakeRepository implements AdminFinanceRepository {
  final payments = <_Payment>[];

  @override
  Future<Result<void>> payCarrier({
    required String courierId,
    required Money amount,
    required CarrierPaymentMethod method,
    required String reference,
    String? note,
  }) async {
    payments.add(_Payment(courierId, amount, method, reference));
    return const Success(null);
  }

  @override
  Future<Result<List<CarrierPayable>>> loadCarrierPayables() async =>
      const Success([_carrier]);

  @override
  Future<Result<FinanceOverview>> loadOverview() async =>
      const Error(ServerFailure('not under test'));

  @override
  Future<Result<String>> syncExchangeRate() async => const Success('');

  @override
  Future<Result<List<PendingTransfer>>> loadPendingTransfers() async =>
      const Success([]);

  @override
  Future<Result<void>> confirmTransfer(String paymentId) async =>
      const Success(null);

  @override
  Future<Result<void>> rejectTransfer(String paymentId, String reason) async =>
      const Success(null);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);

  testWidgets(
    'an operator pays a carrier by offset, and the form holds her to the cash it has',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 1600);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      final repository = _FakeRepository();
      await tester.pumpWidget(_Harness(repository: repository));
      await tester.pumpAndSettle();
      await _capture(tester, 'carrier_payables');

      expect(find.text('مستحقات شركات التوصيل'), findsOneWidget);
      expect(find.text('توصيل الشام'), findsOneWidget);
      expect(find.textContaining('نحنا مديونين للشركة'), findsOneWidget);

      await tester.tap(find.text('ادفعي'));
      await tester.pumpAndSettle();

      // The field opens on the whole bill; choosing an offset brings it down
      // to the 20,000 the carrier actually holds.
      final fields = find.byType(TextField);
      expect(tester.widget<TextField>(fields.at(0)).controller!.text, '30000');
      await tester.tap(find.text('خصم من نقد التحصيل'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(fields.at(0)).controller!.text, '20000');
      await _capture(tester, 'carrier_payables_dialog');

      // More than that, and no reference: both problems are named, and
      // nothing is sent.
      await tester.enterText(fields.at(0), '25000');
      await tester.tap(find.text('سجّلي الدفعة'));
      await tester.pumpAndSettle();

      expect(find.textContaining('ما لازم يتجاوز'), findsOneWidget);
      expect(find.text('رقم الحوالة أو الإيصال مطلوب.'), findsOneWidget);
      expect(repository.payments, isEmpty);

      // Typed on an Arabic keyboard.
      await tester.enterText(fields.at(0), '٢٠٠٠٠');
      await tester.enterText(fields.at(1), 'NET-1');
      await tester.tap(find.text('سجّلي الدفعة'));
      await tester.pumpAndSettle();

      expect(repository.payments, hasLength(1));
      final payment = repository.payments.single;
      expect(payment.courierId, 'c1');
      expect(payment.amount, _syp('20000'));
      expect(payment.method, CarrierPaymentMethod.offset);
      expect(payment.reference, 'NET-1');
      expect(find.text('انسجلت الدفعة.'), findsOneWidget);
    },
  );

  testWidgets('a carrier holding none of our cash can only be paid in cash', (
    tester,
  ) async {
    final repository = _FakeRepository();
    await tester.pumpWidget(
      _Harness(
        repository: repository,
        payables: const [
          CarrierPayable(
            courierId: 'c2',
            name: 'بريد سريع',
            feesOwed: Money(raw: '5000.0000', currency: Currency.syp),
            cashHeld: Money(raw: '0.0000', currency: Currency.syp),
            netPosition: Money(raw: '-5000.0000', currency: Currency.syp),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('ادفعي'));
    await tester.pumpAndSettle();
    // The offset chip is there but inert.
    await tester.tap(find.text('خصم من نقد التحصيل'));
    await tester.pumpAndSettle();
    expect(find.text('المنصة بتحوّل هالمبلغ للشركة.'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(1), 'BANK-7');
    await tester.tap(find.text('سجّلي الدفعة'));
    await tester.pumpAndSettle();

    expect(repository.payments.single.method, CarrierPaymentMethod.cash);
    expect(repository.payments.single.amount, _syp('5000'));
  });
}

class _Harness extends StatelessWidget {
  const _Harness({required this.repository, this.payables = const [_carrier]});

  final _FakeRepository repository;
  final List<CarrierPayable> payables;

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        adminFinanceRepositoryProvider.overrideWithValue(repository),
        carrierPayablesProvider.overrideWith((ref) async => payables),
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
        // Around the navigator, so a dialog is in the picture too.
        builder: (context, child) =>
            RepaintBoundary(key: _captureKey, child: child),
        home: Scaffold(
          backgroundColor: DsColorScheme.light.background,
          body: const SingleChildScrollView(
            padding: EdgeInsets.all(DsSpacing.xl),
            child: CarrierPayablesSection(),
          ),
        ),
      ),
    );
  }
}

Future<void> _capture(WidgetTester tester, String name) async {
  await tester.runAsync(() async {
    final boundary =
        _captureKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ImageByteFormat.png);
    final dir = Directory('build/visual')..createSync(recursive: true);
    File('${dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}
