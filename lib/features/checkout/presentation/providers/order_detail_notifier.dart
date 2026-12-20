import 'package:flutter_riverpod/legacy.dart';
import 'package:ohara/core/result/result.dart';

import 'package:ohara/features/checkout/domain/entities/order.dart';
import 'package:ohara/features/checkout/domain/usecases/checkout_usecases.dart';

class OrderDetailState {
  const OrderDetailState({
    this.isLoading = false,
    this.order,
    this.error,
    this.isActing = false,
  });

  final bool isLoading;
  final OrderDetail? order;
  final String? error;
  final bool isActing;

  OrderDetailState copyWith({
    bool? isLoading,
    OrderDetail? order,
    String? error,
    bool? isActing,
    bool clearError = false,
  }) {
    return OrderDetailState(
      isLoading: isLoading ?? this.isLoading,
      order: order ?? this.order,
      error: clearError ? null : (error ?? this.error),
      isActing: isActing ?? this.isActing,
    );
  }
}

class OrderDetailNotifier extends StateNotifier<OrderDetailState> {
  OrderDetailNotifier({
    required this.orderId,
    required GetOrderUseCase getOrder,
    required CancelOrderUseCase cancelOrder,
    required VerifyPaymentUseCase verifyPayment,
    required ReorderUseCase reorder,
  })  : _getOrder = getOrder,
        _cancelOrder = cancelOrder,
        _verifyPayment = verifyPayment,
        _reorder = reorder,
        super(const OrderDetailState());

  final String orderId;
  final GetOrderUseCase _getOrder;
  final CancelOrderUseCase _cancelOrder;
  final VerifyPaymentUseCase _verifyPayment;
  final ReorderUseCase _reorder;

  Future<void> load() async {
    state = state.copyWith(isLoading: true, clearError: true);
    final result = await _getOrder(orderId);
    if (!mounted) return;
    state = switch (result) {
      Success(:final data) => state.copyWith(isLoading: false, order: data),
      Error(:final failure) =>
        state.copyWith(isLoading: false, error: failure.message),
    };
  }

  Future<bool> cancel({String? reason}) async {
    state = state.copyWith(isActing: true, clearError: true);
    final result = await _cancelOrder(orderId, reason: reason);
    return switch (result) {
      Success(:final data) => () {
          state = state.copyWith(isActing: false, order: data);
          return true;
        }(),
      Error(:final failure) => () {
          state = state.copyWith(isActing: false, error: failure.message);
          return false;
        }(),
    };
  }

  /// «اطلبيه مرة تانية». Null when the request failed — the error is on the
  /// state, where the screen already shows it.
  Future<ReorderOutcome?> reorder() async {
    state = state.copyWith(isActing: true, clearError: true);
    final result = await _reorder(orderId);
    switch (result) {
      case Success(:final data):
        state = state.copyWith(isActing: false);
        return data;
      case Error(:final failure):
        state = state.copyWith(isActing: false, error: failure.message);
        return null;
    }
  }

  Future<bool> verifyPayment() async {
    final payment = state.order?.payment;
    if (payment == null) return false;
    state = state.copyWith(isActing: true, clearError: true);
    final result = await _verifyPayment(payment.id);
    if (result case Error(:final failure)) {
      state = state.copyWith(isActing: false, error: failure.message);
      return false;
    }
    await load();
    state = state.copyWith(isActing: false);
    return true;
  }
}
