import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/features/discovery/domain/entities/product_filters.dart';
import 'package:ohara/features/saved_searches/data/saved_searches_remote_datasource.dart';
import 'package:ohara/features/saved_searches/presentation/saved_searches_providers.dart';

/// «عمليات البحث المحفوظة» — each with how much is new, and its bell.
///
/// [openId] is set when a digest notification opened the screen: that search
/// is replayed straight away, so the tap lands on the new pieces.
class SavedSearchesScreen extends ConsumerStatefulWidget {
  const SavedSearchesScreen({super.key, this.openId});

  final String? openId;

  @override
  ConsumerState<SavedSearchesScreen> createState() =>
      _SavedSearchesScreenState();
}

class _SavedSearchesScreenState extends ConsumerState<SavedSearchesScreen> {
  bool _openedFromLink = false;

  Future<void> _open(SavedSearch search) async {
    await ref.read(savedSearchActionsProvider).opened(search.id);
    if (!mounted) return;
    await context.push(search.searchPath);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final async = ref.watch(savedSearchesProvider);

    final target = widget.openId;
    if (target != null && !_openedFromLink) {
      final match = async.value?.where((row) => row.id == target).firstOrNull;
      if (match != null) {
        _openedFromLink = true;
        WidgetsBinding.instance.addPostFrameCallback((_) => _open(match));
      }
    }

    return Scaffold(
      backgroundColor: c.background,
      appBar: OharaAppBar(title: l10n.savedSearchesTitle),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(savedSearchesProvider),
        child: async.when(
          loading: () => const Center(child: DsLoadingIndicator()),
          error: (_, _) => DsErrorState(
            message: l10n.savedSearchFailed,
            onRetry: () => ref.invalidate(savedSearchesProvider),
          ),
          data: (rows) => rows.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    DsGaps.vXxxl,
                    DsEmptyState(
                      icon: Icons.bookmark_border_rounded,
                      title: l10n.savedSearchesEmptyTitle,
                      message: l10n.savedSearchesEmptyBody,
                    ),
                  ],
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(DsSpacing.lg),
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => DsGaps.vSm,
                  itemBuilder: (context, index) => _SavedSearchTile(
                    search: rows[index],
                    onOpen: () => _open(rows[index]),
                  ),
                ),
        ),
      ),
    );
  }
}

class _SavedSearchTile extends ConsumerWidget {
  const _SavedSearchTile({required this.search, required this.onOpen});

  final SavedSearch search;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final details = [
      if (search.minPrice != null || search.maxPrice != null)
        l10n.savedSearchPrice(
          search.minPrice?.toString() ?? '0',
          search.maxPrice?.toString() ?? '∞',
        ),
      if (search.minRating != null) l10n.savedSearchRating(search.minRating!),
    ].join(' · ');

    return SurfaceCard(
      onTap: onOpen,
      padding: const EdgeInsets.symmetric(
        horizontal: DsSpacing.md,
        vertical: DsSpacing.sm,
      ),
      child: Row(
        children: [
          Icon(Icons.search_rounded, color: c.primary),
          DsGaps.hSm,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  search.name.isEmpty ? l10n.savedSearchUnnamed : search.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.dsText.body.semibold.tint(c.onSurface),
                ),
                if (details.isNotEmpty)
                  Text(
                    details,
                    style: context.dsText.caption.tint(c.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          if (search.newCount > 0)
            DsBadge(
              label: l10n.savedSearchNew(search.newCount),
              tone: DsBadgeTone.primary,
            ),
          IconButton(
            tooltip: search.notify
                ? l10n.savedSearchMute
                : l10n.savedSearchUnmute,
            icon: Icon(
              search.notify
                  ? Icons.notifications_active_rounded
                  : Icons.notifications_off_outlined,
              color: search.notify ? c.primary : c.onSurfaceVariant,
            ),
            onPressed: () => ref
                .read(savedSearchActionsProvider)
                .setNotify(search.id, notify: !search.notify),
          ),
          IconButton(
            tooltip: l10n.savedSearchRemove,
            icon: const Icon(Icons.close_rounded),
            onPressed: () =>
                ref.read(savedSearchActionsProvider).remove(search.id),
          ),
        ],
      ),
    );
  }
}

/// «احفظي البحث» — on the search results, for words or filters she wants
/// to come back to.
class SaveSearchButton extends ConsumerStatefulWidget {
  const SaveSearchButton({
    super.key,
    required this.query,
    required this.filters,
  });

  final String query;
  final ProductFilters filters;

  @override
  ConsumerState<SaveSearchButton> createState() => _SaveSearchButtonState();
}

class _SaveSearchButtonState extends ConsumerState<SaveSearchButton> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return GhostButton(
      label: l10n.savedSearchSave,
      icon: Icons.bookmark_add_outlined,
      size: DsButtonSize.sm,
      onPressed: _busy
          ? null
          : () async {
              setState(() => _busy = true);
              try {
                await ref
                    .read(savedSearchActionsProvider)
                    .save(widget.query, widget.filters);
                if (context.mounted) {
                  DsSnackbar.success(context, l10n.savedSearchSaved);
                }
              } catch (_) {
                if (context.mounted) {
                  DsSnackbar.error(context, l10n.savedSearchFailed);
                }
              } finally {
                if (mounted) setState(() => _busy = false);
              }
            },
    );
  }
}
