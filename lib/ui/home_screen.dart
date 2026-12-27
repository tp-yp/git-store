import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/models.dart';
import '../core/update_service.dart';
import '../platform/device.dart';
import 'add_screen.dart';
import 'categories.dart';
import 'repo_detail.dart';
import 'settings_screen.dart';
import 'strings.dart';
import 'widgets.dart';

const _wide = 860.0;

/// From here on there is room for the categories beside the list.
const _withSidebar = 1040.0;

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller, required this.opened});
  final AppController controller;
  final ValueNotifier<String?> opened;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String? _selected;
  Shelf _shelf = allShelf;

  /// Sorting mode: the repositories that are ticked, or null outside it.
  Set<String>? _ticked;

  AppController get ctl => widget.controller;

  /// A category that was deleted meanwhile falls back to everything.
  Shelf get _shown =>
      _shelf.kind != ShelfKind.category || _shelf.category.isEmpty || ctl.categories.contains(_shelf.category)
      ? _shelf
      : allShelf;

  @override
  void initState() {
    super.initState();
    widget.opened.addListener(_openFromNotification);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _openFromNotification();
      unawaited(_askPermissions());
    });
  }

  @override
  void dispose() {
    widget.opened.removeListener(_openFromNotification);
    super.dispose();
  }

  void _openFromNotification() {
    final id = widget.opened.value;
    if (id == null || !mounted || ctl.find(id) == null) return;
    widget.opened.value = null;
    Navigator.popUntil(context, (r) => r.isFirst);
    _open(id);
  }

  void _open(String id) {
    if (MediaQuery.sizeOf(context).width >= _wide) {
      setState(() => _selected = id);
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (context) => ListenableBuilder(
          listenable: ctl,
          builder: (context, _) {
            final repo = ctl.find(id);
            return Scaffold(
              appBar: AppBar(),
              body: repo == null
                  ? const SizedBox.shrink()
                  : SafeArea(
                      child: RepoDetail(controller: ctl, repo: repo, onRemoved: () => Navigator.pop(context)),
                    ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _add() async {
    final id = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => AddScreen(controller: ctl, category: _shown.category)),
    );
    if (!mounted) return;
    await _askPermissions();
    if (id != null && mounted) _open(id);
  }

  Future<void> _askPermissions() async {
    if (!ctl.shouldAskPermissions) return;
    final s = S.of(context);
    final go = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(s.permTitle),
        content: Text(s.permBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(s.permLater)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(s.permGo)),
        ],
      ),
    );
    ctl.changeSettings((x) => x.permissionsAsked = true);
    if (go ?? false) {
      await ctl.notifier.askPermission();
      if (!await isBatteryUnrestricted()) await askBatteryUnrestricted();
    }
  }

  Future<void> _check() async {
    final result = await ctl.checkAll();
    if (!mounted || result == null) return;
    final error = result.firstError;
    if (error != null) {
      showGitHubError(context, error);
    } else if (result.fresh.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.of(context).allCurrent)));
    }
  }

  void _show(Shelf shelf) => setState(() {
    _shelf = shelf;
    _ticked?.clear();
  });

  void _toggle(String id) => setState(() {
    final ticked = _ticked ??= {};
    if (!ticked.remove(id)) ticked.add(id);
  });

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  /// The sorting mode stays on, so that the next group can be moved too.
  Future<void> _move() async {
    final s = S.of(context);
    final ids = {...?_ticked};
    final to = await pickCategory(context, ctl);
    if (to == null || !mounted) return;
    ctl.setCategory(ids, to);
    setState(() => _ticked?.clear());
    _say(s.moved(ids.length, to.isEmpty ? s.general : to));
  }

  void _archive(bool on) {
    final s = S.of(context);
    final ids = {...?_ticked};
    unawaited(ctl.setArchived(ids, on));
    setState(() => _ticked?.clear());
    _say(on ? s.movedToArchive(ids.length) : s.movedOut(ids.length));
  }

  AppBar _appBar(S s, Shelf shelf) => AppBar(
    title: shelf == allShelf
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(7),
                child: Image.asset('assets/icon.png', width: 30, height: 30, excludeFromSemantics: true),
              ),
              const SizedBox(width: 10),
              Text(s.appName, style: const TextStyle(fontWeight: FontWeight.w600)),
            ],
          )
        : Text(shelfTitle(shelf, s), style: const TextStyle(fontWeight: FontWeight.w600)),
    actions: [
      if (ctl.repos.isNotEmpty) ...[
        IconButton(
          tooltip: s.sortMode,
          onPressed: () => setState(() => _ticked = {}),
          icon: const Icon(Icons.checklist),
        ),
        IconButton(
          tooltip: ctl.checking ? s.checking : s.checkNow,
          onPressed: ctl.checking ? null : _check,
          icon: ctl.checking
              ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
              : const Icon(Icons.refresh),
        ),
      ],
      IconButton(
        tooltip: s.settings,
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => SettingsScreen(controller: ctl)),
        ),
        icon: const Icon(Icons.settings_outlined),
      ),
      const SizedBox(width: 8),
    ],
  );

  AppBar _sortBar(S s, List<TrackedRepo> repos, Set<String> ticked) {
    final all = repos.isNotEmpty && ticked.length == repos.length;
    return AppBar(
      leading: IconButton(
        tooltip: s.close,
        onPressed: () => setState(() => _ticked = null),
        icon: const Icon(Icons.close),
      ),
      title: Text(ticked.isEmpty ? s.sortHint : s.selectedCount(ticked.length), style: const TextStyle(fontSize: 18)),
      actions: [
        IconButton(
          tooltip: all ? s.selectNone : s.selectAll,
          onPressed: repos.isEmpty
              ? null
              : () => setState(() => all ? ticked.clear() : ticked.addAll(repos.map((r) => r.id))),
          icon: Icon(all ? Icons.deselect : Icons.select_all),
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  Widget _sortActions(S s, List<TrackedRepo> repos, Set<String> ticked) {
    final chosen = repos.where((r) => ticked.contains(r.id));
    final none = chosen.isEmpty;
    final favorite = !none && chosen.every((r) => r.favorite);
    final muted = !none && chosen.every((r) => !r.notify);
    final archived = _shown == archiveShelf;
    Widget action(IconData icon, String label, VoidCallback run) => Expanded(
      child: TextButton(
        style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4)),
        onPressed: none ? null : run,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon),
            const SizedBox(height: 4),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)),
          ],
        ),
      ),
    );
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Row(
              children: [
                action(Icons.drive_file_move_outlined, s.category, _move),
                action(
                  favorite ? Icons.star : Icons.star_border,
                  favorite ? s.unfavoriteShort : s.favorites,
                  () => ctl.setFavorite({...ticked}, !favorite),
                ),
                action(
                  muted ? Icons.notifications_outlined : Icons.notifications_off_outlined,
                  muted ? s.unmuteShort : s.muteShort,
                  () => ctl.setNotify({...ticked}, muted),
                ),
                action(
                  archived ? Icons.unarchive_outlined : Icons.archive_outlined,
                  archived ? s.restoreShort : s.archive,
                  () => _archive(!archived),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: ctl,
    builder: (context, _) {
      final s = S.of(context);
      final width = MediaQuery.sizeOf(context).width;
      final wide = width >= _wide, sidebar = width >= _withSidebar;
      final selected = _selected == null ? null : ctl.find(_selected!);
      final shelf = _shown;
      final repos = _sorted(shelf);
      final empty = ctl.repos.isEmpty && ctl.categories.isEmpty;
      // Only what is on screen can be ticked.
      final ticked = _ticked == null || ctl.repos.isEmpty
          ? null
          : (_ticked!..retainAll({for (final r in repos) r.id}));
      final divider = VerticalDivider(width: 1, color: Theme.of(context).colorScheme.outlineVariant);
      return PopScope(
        // Back leaves the sorting mode, then the category, and then the app.
        canPop: ticked == null && shelf == allShelf,
        onPopInvokedWithResult: (popped, _) {
          if (popped) return;
          setState(() => ticked != null ? _ticked = null : _shelf = allShelf);
        },
        child: Scaffold(
          appBar: ticked == null ? _appBar(s, shelf) : _sortBar(s, repos, ticked),
          drawer: empty || sidebar || ticked != null
              ? null
              : Drawer(
                  child: SafeArea(
                    child: Builder(
                      builder: (context) => Sidebar(
                        controller: ctl,
                        shelf: shelf,
                        onSelect: (to) {
                          Scaffold.of(context).closeDrawer();
                          _show(to);
                        },
                        onSort: ctl.repos.isEmpty
                            ? null
                            : () {
                                Scaffold.of(context).closeDrawer();
                                setState(() => _ticked = {});
                              },
                      ),
                    ),
                  ),
                ),
          floatingActionButton: empty || wide || ticked != null || shelf == archiveShelf
              ? null
              : FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.add), label: Text(s.addRepo)),
          bottomNavigationBar: ticked == null ? null : _sortActions(s, repos, ticked),
          body: SafeArea(
            child: empty
                ? _Empty(onAdd: _add)
                : wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (sidebar) ...[
                        SizedBox(
                          width: 216,
                          child: Sidebar(controller: ctl, shelf: shelf, onSelect: _show, onSort: null),
                        ),
                        divider,
                      ],
                      SizedBox(width: sidebar ? 360 : 400, child: _list(s, shelf, repos, ticked, wide: true)),
                      divider,
                      Expanded(
                        child: selected == null
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Text(s.pickOne, textAlign: TextAlign.center),
                                ),
                              )
                            : RepoDetail(
                                key: ValueKey(selected.id),
                                controller: ctl,
                                repo: selected,
                                onRemoved: () => setState(() => _selected = null),
                              ),
                      ),
                    ],
                  )
                : _list(s, shelf, repos, ticked, wide: false),
          ),
        ),
      );
    },
  );

  /// Favorites, then what needs attention, then the order they were added in.
  List<TrackedRepo> _sorted(Shelf shelf) {
    int rank(TrackedRepo r) => switch (statusOf(r)) {
      RepoStatus.downloaded => 0,
      RepoStatus.updateAvailable => 1,
      RepoStatus.needsChoice => 2,
      RepoStatus.available => 3,
      _ => 4,
    };
    final keyed = [
      for (final (i, r) in ctl.repos.indexed)
        if (onShelf(shelf, r)) (favorite: r.favorite ? 0 : 1, rank: rank(r), index: i, repo: r),
    ];
    keyed.sort((a, b) {
      final f = a.favorite.compareTo(b.favorite);
      if (f != 0) return f;
      final c = a.rank.compareTo(b.rank);
      return c != 0 ? c : a.index.compareTo(b.index);
    });
    return [for (final k in keyed) k.repo];
  }

  Widget _list(S s, Shelf shelf, List<TrackedRepo> repos, Set<String>? ticked, {required bool wide}) {
    final n = repos.where(ctl.hasUpdate).length;
    final help = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.45);
    return RefreshIndicator(
      onRefresh: _check,
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 4, 16, wide ? 24 : 96),
        children: [
          if (shelf == archiveShelf)
            Padding(padding: const EdgeInsets.fromLTRB(4, 4, 4, 14), child: Text(s.archiveHelp, style: help)),
          if (n > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
              child: Text(s.updates(n), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
            ),
          if (repos.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 24, 4, 24),
              child: Column(
                children: [
                  Text(s.emptyView, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                  if (shelf.category.isNotEmpty && ctl.repos.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(s.emptyCategoryHelp, textAlign: TextAlign.center, style: help),
                  ],
                ],
              ),
            ),
          for (final r in repos)
            _RepoCard(
              controller: ctl,
              repo: r,
              selected: ticked == null ? wide && r.id == _selected : ticked.contains(r.id),
              ticked: ticked?.contains(r.id),
              onTap: () => ticked == null ? _open(r.id) : _toggle(r.id),
              onLongPress: () => _toggle(r.id),
            ),
          if (wide && ticked == null && shelf != archiveShelf)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: OutlinedButton.icon(
                onPressed: () => unawaited(_add()),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(Icons.add),
                label: Text(s.addRepo),
              ),
            ),
        ],
      ),
    );
  }
}

class _RepoCard extends StatelessWidget {
  const _RepoCard({
    required this.controller,
    required this.repo,
    required this.selected,
    required this.ticked,
    required this.onTap,
    required this.onLongPress,
  });

  final AppController controller;
  final TrackedRepo repo;
  final bool selected;

  /// In sorting mode, whether this one is ticked. Null outside it.
  final bool? ticked;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final s = S.of(context);
    final f = controller.downloads[repo.id]?.fraction;
    final downloading = controller.downloads.containsKey(repo.id);
    final failed = repo.error ?? controller.downloadErrors[repo.id];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: selected ? c.primaryContainer.withValues(alpha: .55) : c.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    RepoAvatar(repo),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Ltr(repo.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                              ),
                              if (repo.favorite) ...[
                                const SizedBox(width: 6),
                                Icon(Icons.star, size: 17, color: c.tertiary, semanticLabel: s.favorites),
                              ],
                              if (!repo.notify) ...[
                                const SizedBox(width: 6),
                                Icon(
                                  Icons.notifications_off_outlined,
                                  size: 16,
                                  color: c.onSurfaceVariant,
                                  semanticLabel: s.muted,
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 5),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (repo.latest != null)
                                Ltr(repo.latest!.tag, style: TextStyle(fontSize: 13.5, color: c.onSurfaceVariant)),
                              StatusChip(statusOf(repo)),
                            ],
                          ),
                          if (failed != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              s.error(failed),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12.5, color: c.error),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    if (ticked != null)
                      ExcludeFocus(child: IgnorePointer(child: Checkbox(value: ticked, onChanged: (_) {})))
                    else if (!repo.archived)
                      RepoAction(controller: controller, repo: repo),
                  ],
                ),
              ),
              if (downloading) LinearProgressIndicator(value: f, minHeight: 3),
            ],
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onAdd});
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            children: [
              Text(s.emptyTitle, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
              Text(
                s.emptyBody,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15.5, height: 1.5, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(onPressed: onAdd, icon: const Icon(Icons.add), label: Text(s.addRepo)),
            ],
          ),
        ),
      ),
    );
  }
}
