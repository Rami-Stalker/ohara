// The app-version contract and the update gate.
//
//   flutter test test/app_version_gate_test.dart
//
// Also writes build/visual/update_required.png for a look at the design.
import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/app_localizations.dart';
import 'package:ohara/core/network/interceptors/app_version_interceptor.dart';
import 'package:ohara/core/platform/app_version.dart';
import 'package:ohara/core/platform/update_required_gate.dart';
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

/// Runs the interceptor's request hook and returns what it would send.
RequestOptions _sent() {
  final options = RequestOptions(path: '/products');
  final handler = _RecordingRequestHandler();
  const AppVersionInterceptor().onRequest(options, handler);
  return handler.options!;
}

class _RecordingRequestHandler extends RequestInterceptorHandler {
  RequestOptions? options;

  @override
  void next(RequestOptions requestOptions) => options = requestOptions;
}

class _RecordingErrorHandler extends ErrorInterceptorHandler {
  @override
  void next(DioException error) {}
}

void _fail(int status, Object? body) {
  final options = RequestOptions(path: '/v1/products');
  const AppVersionInterceptor().onError(
    DioException(
      requestOptions: options,
      response: Response(requestOptions: options, statusCode: status, data: body),
    ),
    _RecordingErrorHandler(),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);
  setUp(() => AppVersion.updateRequired.value = null);

  test('every request says which build is asking', () {
    AppVersion.debugSet('1.0.1');
    final options = _sent();
    expect(options.headers[AppVersionInterceptor.versionHeader], '1.0.1');
    expect(options.headers[AppVersionInterceptor.platformHeader], isNotEmpty);
  });

  test('a 426 raises the gate with the server\'s details', () {
    _fail(426, {
      'statusCode': 426,
      'code': 'UPGRADE_REQUIRED',
      'message': 'حدّثي التطبيق',
      'details': {'min_version': '1.2.0', 'store_url': 'https://play.example/ohara'},
    });
    final requirement = AppVersion.updateRequired.value;
    expect(requirement, isNotNull);
    expect(requirement!.minVersion, '1.2.0');
    expect(requirement.storeUrl, 'https://play.example/ohara');
  });

  test('any other failure leaves the app alone', () {
    for (final status in [400, 401, 403, 429, 500]) {
      _fail(status, {'code': 'UPGRADE_REQUIRED'});
    }
    expect(AppVersion.updateRequired.value, isNull);
  });

  testWidgets('the gate covers the app until she updates or tries again', (tester) async {
    tester.view.physicalSize = const Size(780, 1600);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    var taps = 0;
    await tester.pumpWidget(
      _Harness(
        child: Center(
          child: ElevatedButton(onPressed: () => taps += 1, child: const Text('behind')),
        ),
      ),
    );
    await tester.tap(find.text('behind'));
    expect(taps, 1, reason: 'the app works while nothing is required');

    AppVersion.updateRequired.value = const UpdateRequirement(
      minVersion: '1.2.0',
      storeUrl: 'https://play.example/ohara',
    );
    await tester.pumpAndSettle();
    await _capture(tester, 'update_required');

    expect(find.text('وقت التحديث'), findsOneWidget);
    expect(find.text('لازم النسخة 1.2.0 أو أحدث.'), findsOneWidget);
    expect(find.text('حدّثي التطبيق'), findsOneWidget);
    await tester.tap(find.text('behind'), warnIfMissed: false);
    expect(taps, 1, reason: 'nothing behind the cover can be used');

    await tester.tap(find.text('جرّبي مرة تانية'));
    await tester.pumpAndSettle();
    expect(AppVersion.updateRequired.value, isNull);
    expect(find.text('وقت التحديث'), findsNothing);
  });

  testWidgets('without a safe store link it says where to update instead', (tester) async {
    await tester.pumpWidget(const _Harness(child: SizedBox()));
    for (final link in [null, 'http://play.example/ohara', 'javascript:alert(1)']) {
      AppVersion.updateRequired.value = UpdateRequirement(storeUrl: link);
      await tester.pumpAndSettle();
      expect(find.text('حدّثي التطبيق'), findsNothing, reason: '$link');
      expect(find.text('حدّثي أوهارا من المتجر يلي نزّلتيه منه.'), findsOneWidget, reason: '$link');
    }
  });
}

class _Harness extends StatelessWidget {
  const _Harness({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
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
      builder: (context, page) => RepaintBoundary(
        key: _captureKey,
        child: UpdateRequiredGate(child: page ?? const SizedBox()),
      ),
      home: Scaffold(body: child),
    );
  }
}

Future<void> _capture(WidgetTester tester, String name) async {
  await tester.runAsync(() async {
    final boundary =
        _captureKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ImageByteFormat.png);
    final dir = Directory('build/visual')..createSync(recursive: true);
    File('${dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}
