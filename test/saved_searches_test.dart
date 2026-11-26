// «بحث محفوظ» on the phone: what is sent, what is read back, and the replay.
//
//   flutter test test/saved_searches_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/app_localizations.dart';
import 'package:ohara/features/saved_searches/data/saved_searches_remote_datasource.dart';
import 'package:ohara/features/saved_searches/presentation/saved_searches_providers.dart';
import 'package:ohara/features/saved_searches/presentation/saved_searches_screen.dart';
import 'package:ohara/l10n/app_localizations.dart' as gen;

void main() {
  test('a saved search reads its filters and replays them as a search path', () {
    final search = SavedSearch.fromJson({
      'id': 's1',
      'name': 'فستان سهرة',
      'q': 'فستان سهرة',
      'filters': {'min_price': 100000, 'max_price': 500000, 'rating': 4},
      'notify': true,
      'new_count': 3,
    })!;
    expect(search.newCount, 3);
    expect(search.filters.price.max, 500000);
    expect(search.filters.minRating, 4);
    final uri = Uri.parse(search.searchPath);
    expect(uri.path, '/search');
    expect(uri.queryParameters, {
      'q': 'فستان سهرة',
      'min_price': '100000',
      'max_price': '500000',
      'rating': '4',
    });
  });

  test('a filters-only search has no words in its path', () {
    final search = SavedSearch.fromJson({
      'id': 's2',
      'q': '',
      'filters': {'max_price': 50000},
    })!;
    expect(Uri.parse(search.searchPath).queryParameters, {'max_price': '50000'});
  });

  testWidgets('the list shows what is new and the bell', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          savedSearchesProvider.overrideWith(
            (ref) async => [
              SavedSearch.fromJson({
                'id': 's1',
                'name': 'شنطة جلد',
                'q': 'شنطة جلد',
                'filters': {'max_price': 300000},
                'notify': true,
                'new_count': 2,
              })!,
            ],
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
          home: const SavedSearchesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('شنطة جلد'), findsOneWidget);
    expect(find.text('2 جديد'), findsOneWidget);
    expect(find.byIcon(Icons.notifications_active_rounded), findsOneWidget);
  });
}
