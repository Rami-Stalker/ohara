// «ملخص المراجعات» and «أكملي الإطلالة» on the phone.
//
//   flutter test test/smart_shopping_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/app_localizations.dart';
import 'package:ohara/features/smart_shopping/data/smart_shopping_remote_datasource.dart';
import 'package:ohara/features/smart_shopping/presentation/smart_shopping_widgets.dart';
import 'package:ohara/l10n/app_localizations.dart' as gen;

final _wire = <String, dynamic>{
  'summary': {
    'summary': 'معظم اللي اشتروها راضيين (4.6 من 5). المقاس صغير شوي.',
    'generated_by': 'ai',
    'reviews_count': 12,
    'average': 4.6,
    'fit': {'small': 60, 'true_to_size': 35, 'large': 5, 'votes': 10},
    'praised': [
      {'key': 'quality', 'label': 'الخامة والجودة'},
    ],
    'criticised': [
      {'key': 'delivery', 'label': 'التوصيل'},
    ],
  },
};

Widget _host(Widget child, ReviewSummary? summary) => ProviderScope(
  overrides: [
    reviewSummaryProvider.overrideWith((ref, id) async => summary),
    completeTheLookProvider.overrideWith((ref, id) async => const []),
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
    home: Scaffold(body: child),
  ),
);

void main() {
  test('a summary reads its figures, aspects and who wrote it', () {
    final summary = reviewSummaryFromJson(_wire)!;
    expect(summary.reviewsCount, 12);
    expect(summary.byModel, isTrue);
    expect(summary.fitSmall, 60);
    expect(summary.praised, ['الخامة والجودة']);
    expect(reviewSummaryFromJson({'summary': null}), isNull);
  });

  testWidgets('the card shows the gist, the aspects and the AI note', (tester) async {
    await tester.pumpWidget(
      _host(const ReviewSummaryCard(productId: 'p1'), reviewSummaryFromJson(_wire)),
    );
    await tester.pumpAndSettle();
    expect(find.text('شو بيحكوا عنها'), findsOneWidget);
    expect(find.text('من 12 تقييم'), findsOneWidget);
    expect(find.text('الخامة والجودة'), findsOneWidget);
    expect(find.text('التوصيل'), findsOneWidget);
    expect(find.textContaining('آلياً'), findsOneWidget);
  });

  testWidgets('no summary and no look: nothing on the page', (tester) async {
    await tester.pumpWidget(
      _host(
        const Column(
          children: [
            ReviewSummaryCard(productId: 'p1'),
            CompleteTheLookRail(productId: 'p1'),
          ],
        ),
        null,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SurfaceCard), findsNothing);
    expect(find.text('أكملي الإطلالة'), findsNothing);
  });
}
