import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/features/chat/presentation/widgets/chat_input.dart';
import 'package:ohara/features/seller_quick_replies/data/datasources/quick_replies_remote_datasource.dart';
import 'package:ohara/features/seller_quick_replies/domain/entities/quick_reply.dart';
import 'package:ohara/features/seller_quick_replies/presentation/providers/quick_replies_provider.dart';
import 'package:ohara/features/seller_quick_replies/presentation/widgets/quick_replies_sheet.dart';
import 'package:ohara/l10n/app_localizations.dart';

final class _Source extends QuickRepliesRemoteDataSource {
  _Source(this.rows) : super(Dio());

  final List<QuickReply> rows;
  final used = <String>[];
  var _next = 0;

  @override
  Future<List<QuickReply>> list() async => List.of(rows);

  @override
  Future<QuickReply> create({
    required String title,
    required String body,
  }) async {
    final reply = QuickReply(id: 'n${_next++}', title: title, body: body);
    rows.add(reply);
    return reply;
  }

  @override
  Future<void> markUsed(String id) async => used.add(id);
}

Widget _app(Widget home, {List<Override> overrides = const []}) =>
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: AppTheme.light,
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(body: home),
      ),
    );

void main() {
  group('filling a reply', () {
    const reply = QuickReply(
      id: '1',
      title: 'متوفر',
      body: 'أهلين {الاسم}، القطعة متوفرة',
    );

    test('her first name goes where the token is', () {
      expect(reply.fill('ريم الخطيب'), 'أهلين ريم، القطعة متوفرة');
    });

    test('with no name the token goes, never reaching her as braces', () {
      expect(reply.fill(null), 'أهلين القطعة متوفرة');
      expect(reply.fill('  '), 'أهلين القطعة متوفرة');
    });

    test('the English token is honoured too', () {
      const en = QuickReply(id: '2', title: 'Hi', body: 'Hi {name}!');
      expect(en.fill('Sara Ali'), 'Hi Sara!');
      expect(QuickReply.tokenFor('ar'), '{الاسم}');
      expect(QuickReply.tokenFor('en'), '{name}');
    });
  });

  testWidgets('a ready reply lands in the field and is not sent', (
    tester,
  ) async {
    final sent = <String>[];
    await tester.pumpWidget(
      _app(
        ChatInput(
          onSend: sent.add,
          onQuickReply: () async => 'القطعة متوفرة',
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'أهلين');
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    // The cursor sits after what she typed; the reply goes in there.
    await tester.tap(find.byIcon(Icons.bolt_rounded));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, 'أهلين القطعة متوفرة');
    expect(sent, isEmpty);
  });

  testWidgets('a customer has no ready replies', (tester) async {
    await tester.pumpWidget(_app(ChatInput(onSend: (_) {})));
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.bolt_rounded), findsNothing);
  });

  testWidgets('starters fill an empty list; a pick comes back filled', (
    tester,
  ) async {
    final source = _Source([]);
    String? picked;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                picked = await QuickRepliesSheet.show(
                  context,
                  customerName: 'لمى حداد',
                ),
            child: const Text('open'),
          ),
        ),
        overrides: [quickRepliesDataSourceProvider.overrideWithValue(source)],
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('ابدئي بواحد من هدول:'), findsOneWidget);
    await tester.tap(find.text('متوفر'));
    await tester.pumpAndSettle();
    expect(source.rows.single.body, contains('{الاسم}'));
    expect(find.text('ابدئي بواحد من هدول:'), findsNothing);

    // Shown and returned with her customer's name in it.
    expect(find.textContaining('أهلين لمى!'), findsOneWidget);
    await tester.tap(find.textContaining('أهلين لمى!'));
    await tester.pumpAndSettle();
    expect(picked, startsWith('أهلين لمى!'));
    expect(source.used, [source.rows.single.id]);
  });
}
