import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/errors/failure.dart';
import 'package:ohara/core/result/result.dart';
import 'package:ohara/core/shared/entities/category.dart';
import 'package:ohara/core/shared/entities/media.dart';
import 'package:ohara/core/shared/value_objects/money.dart';
import 'package:ohara/features/seller_products/domain/entities/bulk_update.dart';
import 'package:ohara/features/seller_products/domain/entities/managed_product.dart';
import 'package:ohara/features/seller_products/domain/entities/product_status.dart';
import 'package:ohara/features/seller_products/domain/repositories/seller_products_repository.dart';
import 'package:ohara/features/seller_products/domain/usecases/adjust_stock_usecase.dart';
import 'package:ohara/features/seller_products/domain/usecases/archive_listing_usecase.dart';
import 'package:ohara/features/seller_products/domain/usecases/bulk_update_listings_usecase.dart';
import 'package:ohara/features/seller_products/domain/usecases/get_my_products_usecase.dart';
import 'package:ohara/features/seller_products/domain/usecases/set_product_status_usecase.dart';
import 'package:ohara/features/seller_products/presentation/providers/my_products_notifier.dart';
import 'package:ohara/features/seller_products/presentation/widgets/bulk_change_sheet.dart';
import 'package:ohara/l10n/app_localizations.dart';

const _category = Category(id: 'c', slug: 'c', nameAr: 'فئة', nameEn: 'Cat');

ManagedProduct _listing(
  String id, {
  String price = '100000',
  int stock = 5,
  ProductStatus status = ProductStatus.active,
}) => ManagedProduct(
  id: id,
  productId: 'p-$id',
  title: 'قطعة $id',
  description: 'وصف',
  category: _category,
  price: Money(raw: price, currency: Currency.syp),
  stock: stock,
  status: status,
  media: const [MediaItem(url: '/media/public/x.jpg')],
  createdAt: DateTime(2026, 1, 1),
);

/// What the server answers a bulk change with: the offer alone.
ManagedProduct _offerOnly(String id, String price, int stock) => ManagedProduct(
  id: id,
  productId: '',
  title: '',
  description: '',
  category: _category,
  price: Money(raw: price, currency: Currency.syp),
  stock: stock,
  status: stock == 0 ? ProductStatus.outOfStock : ProductStatus.active,
  createdAt: DateTime(2026, 1, 1),
);

final class _Repo implements SellerProductsRepository {
  _Repo(this.shelf);

  final List<ManagedProduct> shelf;
  List<String>? sentIds;
  BulkChange? sentChange;
  bool fail = false;

  @override
  Future<Result<ManagedProductPage>> getMyProducts({
    int page = 1,
    int limit = 20,
    ProductStatus? status,
    String? query,
    String? sort,
  }) async => Success(
    ManagedProductPage(
      items: shelf,
      page: 1,
      totalPages: 1,
      hasNextPage: false,
    ),
  );

  @override
  Future<Result<BulkOutcome>> bulkUpdate(
    List<String> offerIds,
    BulkChange change,
  ) async {
    sentIds = offerIds;
    sentChange = change;
    if (fail) return const Error(ServerFailure('في عرض محذوف'));
    return Success(
      BulkOutcome(
        updated: offerIds.length,
        clearedCompareAt: 0,
        offers: [for (final id in offerIds) _offerOnly(id, '110000', 7)],
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

MyProductsNotifier _notifier(_Repo repo) => MyProductsNotifier(
  getMyProducts: GetMyProductsUseCase(repo),
  archiveListing: ArchiveListingUseCase(repo),
  setProductStatus: SetProductStatusUseCase(repo),
  adjustStock: AdjustStockUseCase(repo),
  bulkUpdate: BulkUpdateListingsUseCase(repo),
);

void main() {
  group('bulk change', () {
    test('an offer-only answer keeps the name and photo on screen', () async {
      final repo = _Repo([_listing('a'), _listing('b'), _listing('c')]);
      final notifier = _notifier(repo);
      await notifier.load();

      notifier
        ..toggleSelected(notifier.state.products[0])
        ..toggleSelected(notifier.state.products[2]);
      expect(notifier.state.selecting, isTrue);

      final outcome = await notifier.applyBulk(
        const BulkChange(pricePercent: 10, stockDelta: 2),
      );
      expect(outcome?.updated, 2);
      expect(repo.sentIds, unorderedEquals(['a', 'c']));

      final a = notifier.state.products.firstWhere((p) => p.id == 'a');
      expect(a.price.raw, '110000');
      expect(a.stock, 7);
      expect(a.title, 'قطعة a', reason: 'the catalogue half survives');
      expect(a.productId, 'p-a');
      expect(a.media, isNotEmpty);
      final b = notifier.state.products.firstWhere((p) => p.id == 'b');
      expect(b.price.raw, '100000', reason: 'an unpicked row is untouched');

      expect(notifier.state.selecting, isFalse);
      expect(notifier.state.selected, isEmpty);
    });

    test('an archived listing is never picked', () async {
      final repo = _Repo([
        _listing('a'),
        _listing('z', status: ProductStatus.archived),
      ]);
      final notifier = _notifier(repo);
      await notifier.load();
      notifier.toggleSelected(notifier.state.products[1]);
      expect(notifier.state.selected, isEmpty);
      notifier.selectAllShown();
      expect(notifier.state.selected, {'a'});
    });

    test('a refused batch keeps her picks and says why', () async {
      final repo = _Repo([_listing('a')])..fail = true;
      final notifier = _notifier(repo);
      await notifier.load();
      notifier.toggleSelected(notifier.state.products[0]);
      final outcome = await notifier.applyBulk(
        const BulkChange(pricePercent: -5),
      );
      expect(outcome, isNull);
      expect(notifier.state.error, isNotNull);
      expect(notifier.state.selected, {'a'});
      expect(notifier.state.isBulkSaving, isFalse);
    });

    test('a new filter drops the picks it would hide', () async {
      final notifier = _notifier(_Repo([_listing('a')]));
      await notifier.load();
      notifier.toggleSelected(notifier.state.products[0]);
      await notifier.setFilter(ProductStatus.draft);
      expect(notifier.state.selected, isEmpty);
    });

    test('an empty or out-of-range change is not valid', () {
      expect(const BulkChange().isValid, isFalse);
      expect(const BulkChange(pricePercent: 150).isValid, isFalse);
      expect(const BulkChange(pricePercent: -60).isValid, isFalse);
      expect(const BulkChange(stockDelta: 20000).isValid, isFalse);
      expect(const BulkChange(pricePercent: 10).isValid, isTrue);
      expect(const BulkChange(stockDelta: -3).isValid, isTrue);
    });
  });

  testWidgets('the sheet previews the percent and refuses a bad one', (
    tester,
  ) async {
    BulkChange? popped;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => popped = await BulkChangeSheet.show(
                context,
                count: 2,
                sample: _listing('a', price: '850000'),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final apply = find.widgetWithText(DsButton, 'طبّقي');
    expect(tester.widget<DsButton>(apply).onPressed, isNull);

    // Arabic-Indic digits, as an Arabic keyboard types them.
    await tester.enterText(find.byType(TextField).first, '٢٠٠');
    await tester.pump();
    expect(find.text('بين ‎-50٪ و +100٪'), findsOneWidget);
    expect(tester.widget<DsButton>(apply).onPressed, isNull);

    await tester.enterText(find.byType(TextField).first, '١٠');
    await tester.pump();
    expect(find.textContaining('935,000'), findsOneWidget);

    await tester.ensureVisible(apply);
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(popped?.pricePercent, 10);
    expect(popped?.stockDelta, 0);
  });
}
