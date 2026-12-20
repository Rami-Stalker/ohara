import 'package:flutter_riverpod/legacy.dart';

import 'package:ohara/features/seller_dashboard/domain/entities/seller_analytics.dart';
import 'package:ohara/features/seller_dashboard/domain/entities/seller_chart_data.dart';
import 'package:ohara/features/seller_dashboard/domain/usecases/get_seller_dashboard_usecase.dart';
import 'package:ohara/features/seller_dashboard/presentation/providers/seller_dashboard_message.dart';
import 'package:ohara/features/seller_dashboard/presentation/providers/seller_dashboard_state.dart';

class SellerDashboardNotifier extends StateNotifier<SellerDashboardState> {
  SellerDashboardNotifier({required this.getDashboard})
    : super(const SellerDashboardState());

  final GetSellerDashboardUseCase getDashboard;

  bool _loading = false;

  Future<void> load({bool quiet = false}) async {
    if (_loading) return;
    _loading = true;
    // A background re-read keeps the figures she is looking at on screen
    // instead of flashing the skeleton every time an order arrives.
    if (!quiet || state.data == null) {
      state = state.copyWith(isLoading: true, error: null);
    }
    try {
      final data = await getDashboard();
      if (!mounted) return;
      state = state.copyWith(data: data, isLoading: false, error: null);
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        // A failed quiet refresh leaves the last good figures alone.
        error: quiet && state.data != null
            ? state.error
            : SellerDashboardMessage.loadFailed,
      );
    } finally {
      _loading = false;
    }
  }

  Future<void> refresh() => load(quiet: true);

  void setRevenuePeriod(RevenuePeriod period) {
    state = state.copyWith(selectedRevenuePeriod: period);
  }

  void setChartPeriod(ChartPeriod period) {
    state = state.copyWith(selectedChartPeriod: period);
  }
}
