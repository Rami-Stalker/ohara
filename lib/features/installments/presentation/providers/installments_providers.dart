import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ohara/core/presentation/providers/core_providers.dart';
import 'package:ohara/core/shared/value_objects/money.dart';
import 'package:ohara/features/auth/presentation/providers/auth_provider.dart';
import 'package:ohara/features/installments/data/datasources/installments_remote_datasource.dart';
import 'package:ohara/features/installments/domain/entities/installment.dart';

/// «قسّطيها», wired — the same shape as «مناسباتي»: `FutureProvider`s for
/// reads and one actions object for the write, which invalidates the reads it
/// changed.

final installmentsDataSourceProvider = Provider<InstallmentsRemoteDataSource>(
  (ref) => InstallmentsRemoteDataSourceImpl(ref.watch(dioProvider)),
);

/// What a total would split into, for whoever is signed in.
///
/// Keyed by the amount so the checkout's quote follows the basket, and
/// rebuilt when the account changes — eligibility is a fact about her.
final installmentQuoteProvider = FutureProvider.autoDispose
    .family<InstallmentQuote, Money>((ref, total) async {
      final userId = ref.watch(authNotifierProvider.select((s) => s.user?.id));
      if (total.isZero) return const InstallmentQuote.unavailable();
      // A guest never qualifies, and the server would only say so: answered
      // here, without a request on every product page she browses.
      if (userId == null) return const InstallmentQuote.guest();
      try {
        return await ref.watch(installmentsDataSourceProvider).quote(total);
      } catch (_) {
        // A teaser that fails is a teaser that is not shown — never an error
        // on the product page or a blocked checkout.
        return const InstallmentQuote.unavailable();
      }
    });

final installmentPlansProvider =
    FutureProvider.autoDispose<List<InstallmentPlan>>((ref) {
      ref.watch(authNotifierProvider.select((s) => s.user?.id));
      return ref.watch(installmentsDataSourceProvider).plans();
    });

final installmentPlanProvider = FutureProvider.autoDispose
    .family<InstallmentPlan, String>(
      (ref, id) => ref.watch(installmentsDataSourceProvider).plan(id),
    );

class InstallmentActions {
  InstallmentActions(this._ref);

  final Ref _ref;

  Future<InstallmentPlan> pay(
    String installmentId, {
    required String method,
    String? reference,
  }) async {
    final plan = await _ref
        .read(installmentsDataSourceProvider)
        .pay(installmentId, method: method, reference: reference);
    _ref
      ..invalidate(installmentPlansProvider)
      ..invalidate(installmentPlanProvider(plan.id));
    return plan;
  }
}

final installmentActionsProvider = Provider<InstallmentActions>(
  InstallmentActions.new,
);
