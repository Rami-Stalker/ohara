import 'package:dio/dio.dart';

import 'package:ohara/core/platform/app_version.dart';

/// Says which build is calling, and listens for "update first".
///
/// Every request carries `X-App-Version` and `X-App-Platform`. The server
/// compares the version against its minimum and, for an older build, answers
/// 426 with the store to update from; this raises
/// [AppVersion.updateRequired], and the update gate covers the app.
///
/// The headers matter even while no minimum is set: a build that does not
/// send them can never be told to update, and builds already on phones cannot
/// be taught to later.
class AppVersionInterceptor extends Interceptor {
  const AppVersionInterceptor();

  static const versionHeader = 'X-App-Version';
  static const platformHeader = 'X-App-Platform';
  static const upgradeRequired = 426;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    options.headers[versionHeader] = AppVersion.current;
    options.headers[platformHeader] = AppVersion.platform;
    handler.next(options);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final response = err.response;
    if (response?.statusCode == upgradeRequired) {
      AppVersion.updateRequired.value = requirementFrom(response?.data);
    }
    handler.next(err);
  }

  /// `{ message, code, details: { min_version, store_url } }`, as the API's
  /// error filter shapes a 426.
  static UpdateRequirement requirementFrom(Object? data) {
    final body = data is Map ? data : const {};
    final details = body['details'] is Map ? body['details'] as Map : const {};
    String? text(Object? value) =>
        value is String && value.trim().isNotEmpty ? value.trim() : null;
    return UpdateRequirement(
      minVersion: text(details['min_version']),
      storeUrl: text(details['store_url']),
      message: text(body['message']),
    );
  }
}
