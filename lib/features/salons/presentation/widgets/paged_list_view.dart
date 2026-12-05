import 'package:flutter/material.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/features/salons/presentation/providers/paged_list.dart';

/// A [PagedListState] on screen: loading, failed, empty, or the items — with
/// the next page fetched as she nears the end, and pull-to-refresh on every
/// one of those states, the empty and the failed included.
class PagedListView<T> extends StatelessWidget {
  const PagedListView({
    super.key,
    required this.state,
    required this.onRefresh,
    required this.onLoadMore,
    required this.itemBuilder,
    required this.empty,
    required this.errorMessage,
    this.padding = const EdgeInsets.all(DsSpacing.lg),
  });

  final PagedListState<T> state;
  final Future<void> Function() onRefresh;
  final VoidCallback onLoadMore;
  final Widget Function(BuildContext context, T item) itemBuilder;
  final Widget empty;
  final String errorMessage;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.metrics.extentAfter < 400) onLoadMore();
          return false;
        },
        child: _body(context),
      ),
    );
  }

  Widget _body(BuildContext context) {
    // Scrollable in every state, so pull-to-refresh works on all of them.
    Widget scrollable(Widget child) => ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        const SizedBox(height: DsSpacing.xxxl),
        child,
      ],
    );

    if (state.isLoading && state.items.isEmpty) {
      return scrollable(const Center(child: DsLoadingIndicator()));
    }
    if (state.hasError && state.items.isEmpty) {
      return scrollable(
        DsErrorState(message: errorMessage, onRetry: () => onRefresh()),
      );
    }
    if (state.isEmpty) return scrollable(empty);

    final count = state.items.length + (state.isLoadingMore ? 1 : 0);
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: padding,
      itemCount: count,
      separatorBuilder: (_, _) => DsGaps.vMd,
      itemBuilder: (context, index) {
        if (index >= state.items.length) {
          return const Padding(
            padding: EdgeInsets.all(DsSpacing.md),
            child: Center(child: DsLoadingIndicator()),
          );
        }
        return itemBuilder(context, state.items[index]);
      },
    );
  }
}
