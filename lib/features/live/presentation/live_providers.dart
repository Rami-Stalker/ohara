import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ohara/core/presentation/providers/core_providers.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/live/data/live_remote_datasource.dart';

final liveDataSourceProvider = Provider<LiveRemoteDataSource>(
  (ref) => LiveRemoteDataSourceImpl(ref.watch(dioProvider)),
);

/// On now, then coming up. Re-read when she signs in, for «ذكّريني».
final liveFeedProvider = FutureProvider.autoDispose<List<LiveStream>>((ref) {
  ref.watch(authNotifierProvider.select((s) => s.user?.id));
  return ref.watch(liveDataSourceProvider).feed();
});

/// A boutique's own streams, for the studio.
final myLiveStreamsProvider = FutureProvider.autoDispose<List<LiveStream>>(
  (ref) => ref.watch(liveDataSourceProvider).mine(),
);
