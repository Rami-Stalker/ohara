import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'package:ohara/core/notifications/activity_signals.dart';
import 'package:ohara/core/presentation/providers/core_providers.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/seller_dashboard/data/datasources/impl/seller_dashboard_remote_datasource.dart';
import 'package:ohara/features/seller_dashboard/data/datasources/seller_dashboard_datasource.dart';
import 'package:ohara/features/seller_dashboard/data/repositories/seller_dashboard_repository_impl.dart';
import 'package:ohara/features/seller_dashboard/domain/repositories/seller_dashboard_repository.dart';
import 'package:ohara/features/seller_dashboard/domain/usecases/get_seller_dashboard_usecase.dart';
import 'package:ohara/features/seller_dashboard/presentation/providers/seller_dashboard_notifier.dart';
import 'package:ohara/features/seller_dashboard/presentation/providers/seller_dashboard_state.dart';

final sellerDashboardDataSourceProvider = Provider<SellerDashboardDataSource>(
  (ref) => SellerDashboardRemoteDataSource(ref.watch(dioProvider)),
);

final sellerDashboardRepositoryProvider = Provider<SellerDashboardRepository>(
  (ref) => SellerDashboardRepositoryImpl(
    source: ref.watch(sellerDashboardDataSourceProvider),
  ),
);

final getSellerDashboardUseCaseProvider = Provider(
  (ref) =>
      GetSellerDashboardUseCase(ref.watch(sellerDashboardRepositoryProvider)),
);

/// Her shop's figures.
///
/// Scoped to the signed-in account: this used to load once for the life of
/// the app, so a phone that signed out of one shop and into another showed
/// the first shop's orders, and a new order never moved the counts until the
/// app was killed. It now rebuilds when the account changes and re-reads when
/// order activity arrives or she comes back to the Home tab.
final sellerDashboardNotifierProvider =
    StateNotifierProvider<SellerDashboardNotifier, SellerDashboardState>((ref) {
      ref.watch(authNotifierProvider.select((s) => s.user?.id));
      final notifier = SellerDashboardNotifier(
        getDashboard: ref.watch(getSellerDashboardUseCaseProvider),
      )..load();
      ref.listen(orderActivityProvider, (_, _) => notifier.refresh());
      ref.listen(
        tabEnteredProvider(sellerDashboardBranch),
        (_, _) => notifier.refresh(),
      );
      return notifier;
    });

/// The seller Home tab's index in the shell — mirrors `AppShell`.
const sellerDashboardBranch = 4;
