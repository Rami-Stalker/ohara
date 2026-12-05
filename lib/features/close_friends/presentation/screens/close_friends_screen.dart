import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/features/close_friends/data/close_friends_remote_datasource.dart';
import 'package:ohara/features/close_friends/presentation/providers/close_friends_providers.dart';

/// «المقرّبات» — her private list, and the people she might add to it.
///
/// One page, two sections: who is on the list now, and suggestions she can
/// search. Toggling is instant and optimistic; a failure puts the row back.
class CloseFriendsScreen extends ConsumerStatefulWidget {
  const CloseFriendsScreen({super.key});

  @override
  ConsumerState<CloseFriendsScreen> createState() => _CloseFriendsScreenState();
}

class _CloseFriendsScreenState extends ConsumerState<CloseFriendsScreen> {
  final _search = TextEditingController();
  Timer? _debounce;
  String _query = '';

  /// Rows toggled on this screen, keyed by user — shown before the server
  /// answers, and rolled back if it says no.
  final Map<String, bool> _pending = {};

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onSearch(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) setState(() => _query = value.trim());
    });
  }

  Future<void> _toggle(CloseFriendEntry entry, bool onList) async {
    setState(() => _pending[entry.user.id] = onList);
    try {
      await ref
          .read(closeFriendActionsProvider)
          .set(entry.user.id, onList: onList);
    } catch (_) {
      if (mounted) DsSnackbar.error(context, context.l10n.storyStickerFailed);
    } finally {
      if (mounted) setState(() => _pending.remove(entry.user.id));
    }
  }

  bool _isOn(CloseFriendEntry entry) =>
      _pending[entry.user.id] ?? entry.isCloseFriend;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final list = ref.watch(closeFriendsProvider);
    final suggestions = ref.watch(closeFriendSuggestionsProvider(_query));

    return Scaffold(
      backgroundColor: c.background,
      appBar: OharaAppBar(title: l10n.closeFriendsTitle),
      body: RefreshIndicator(
        onRefresh: () async {
          ref
            ..invalidate(closeFriendsProvider)
            ..invalidate(closeFriendSuggestionsProvider);
        },
        child: ListView(
          padding: const EdgeInsets.all(DsSpacing.lg),
          children: [
            Row(
              children: [
                Icon(Icons.stars_rounded, color: c.success),
                DsGaps.hSm,
                Expanded(
                  child: Text(
                    l10n.closeFriendsSubtitle,
                    style: context.dsText.caption.tint(c.onSurfaceVariant),
                  ),
                ),
              ],
            ),
            DsGaps.vLg,
            DsInputField(
              controller: _search,
              hint: l10n.closeFriendsSearch,
              prefixIcon: const Icon(Icons.search_rounded),
              onChanged: _onSearch,
            ),
            DsGaps.vLg,
            if (_query.isEmpty) ...[
              _SectionTitle(
                title: l10n.closeFriendsOnList,
                trailing: list.value == null
                    ? null
                    : l10n.closeFriendsCount(list.value!.length),
              ),
              list.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(DsSpacing.lg),
                  child: Center(child: DsLoadingIndicator()),
                ),
                error: (_, _) => DsErrorState(
                  message: l10n.closeFriendsLoadError,
                  onRetry: () => ref.invalidate(closeFriendsProvider),
                ),
                data: (rows) => rows.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: DsSpacing.md,
                        ),
                        child: Text(
                          l10n.closeFriendsEmpty,
                          style: context.dsText.caption.tint(
                            c.onSurfaceVariant,
                          ),
                        ),
                      )
                    : Column(
                        children: [
                          for (final entry in rows)
                            _PersonRow(
                              entry: entry,
                              onList: _isOn(entry),
                              onChanged: (value) => _toggle(entry, value),
                            ),
                        ],
                      ),
              ),
              DsGaps.vLg,
            ],
            _SectionTitle(title: l10n.closeFriendsSuggested),
            suggestions.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(DsSpacing.lg),
                child: Center(child: DsLoadingIndicator()),
              ),
              error: (_, _) => DsErrorState(
                message: l10n.closeFriendsLoadError,
                onRetry: () =>
                    ref.invalidate(closeFriendSuggestionsProvider(_query)),
              ),
              data: (rows) => Column(
                children: [
                  for (final entry in rows)
                    if (_query.isNotEmpty || !entry.isCloseFriend)
                      _PersonRow(
                        entry: entry,
                        onList: _isOn(entry),
                        onChanged: (value) => _toggle(entry, value),
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    return Padding(
      padding: const EdgeInsets.only(bottom: DsSpacing.xs),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: context.dsText.tileTitle.bold.tint(c.onSurface),
            ),
          ),
          if (trailing != null)
            Text(
              trailing!,
              style: context.dsText.caption.tint(c.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({
    required this.entry,
    required this.onList,
    required this.onChanged,
  });

  final CloseFriendEntry entry;
  final bool onList;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.dsColors;
    final l10n = context.l10n;
    final user = entry.user;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: DsSpacing.xs),
      child: Row(
        children: [
          DsAvatar(imageUrl: user.imageUrl, name: user.name, size: 44),
          DsGaps.hSm,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.dsText.body.semibold.tint(c.onSurface),
                ),
                Text(
                  entry.mutual
                      ? '@${user.username} · ${l10n.closeFriendsMutual}'
                      : '@${user.username}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.dsText.caption.tint(c.onSurfaceVariant),
                ),
              ],
            ),
          ),
          DsGaps.hSm,
          onList
              ? SecondaryButton(
                  label: l10n.closeFriendsRemove,
                  size: DsButtonSize.sm,
                  isExpanded: false,
                  onPressed: () => onChanged(false),
                )
              : PrimaryButton(
                  label: l10n.closeFriendsAdd,
                  size: DsButtonSize.sm,
                  isExpanded: false,
                  onPressed: () => onChanged(true),
                ),
        ],
      ),
    );
  }
}
