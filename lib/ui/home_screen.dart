import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/models.dart';
import '../core/update_service.dart';
import '../platform/device.dart';
import 'add_screen.dart';
import 'repo_detail.dart';
import 'settings_screen.dart';
import 'strings.dart';
import 'widgets.dart';

const _wide = 860.0;

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller, required this.opened});
  final AppController controller;
  final ValueNotifier<String?> opened;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String? _selected;

  AppController get ctl => widget.controller;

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
      MaterialPageRoute(builder: (_) => AddScreen(controller: ctl)),
    );
    if (id == null || !mounted) return;
    await _askPermissions();
    if (mounted) _open(id);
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

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: ctl,
    builder: (context, _) {
      final s = S.of(context);
      final wide = MediaQuery.sizeOf(context).width >= _wide;
      final selected = _selected == null ? null : ctl.find(_selected!);
      return Scaffold(
        appBar: AppBar(
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(7),
                child: Image.asset('assets/icon.png', width: 30, height: 30, excludeFromSemantics: true),
              ),
              const SizedBox(width: 10),
              Text(s.appName, style: const TextStyle(fontWeight: FontWeight.w600)),
            ],
          ),
          actions: [
            if (ctl.repos.isNotEmpty)
              IconButton(
                tooltip: ctl.checking ? s.checking : s.checkNow,
                onPressed: ctl.checking ? null : _check,
                icon: ctl.checking
                    ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
                    : const Icon(Icons.refresh),
              ),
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
        ),
        floatingActionButton: ctl.repos.isEmpty || wide
            ? null
            : FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.add), label: Text(s.addRepo)),
        body: SafeArea(
          child: ctl.repos.isEmpty
              ? _Empty(onAdd: _add)
              : wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(width: 400, child: _list(s, wide: true)),
                    VerticalDivider(width: 1, color: Theme.of(context).colorScheme.outlineVariant),
                    Expanded(
                      child: selected == null
                          ? Center(child: Text(s.pickOne))
                          : RepoDetail(
                              key: ValueKey(selected.id),
                              controller: ctl,
                              repo: selected,
                              onRemoved: () => setState(() => _selected = null),
                            ),
                    ),
                  ],
                )
              : _list(s, wide: false),
        ),
      );
    },
  );

  Widget _list(S s, {required bool wide}) {
    // What needs attention first, then the order they were added in.
    int rank(TrackedRepo r) => switch (statusOf(r)) {
      RepoStatus.downloaded => 0,
      RepoStatus.updateAvailable => 1,
      RepoStatus.needsChoice => 2,
      RepoStatus.available => 3,
      _ => 4,
    };
    final sorted = ctl.repos.indexed.toList()
      ..sort((a, b) {
        final c = rank(a.$2).compareTo(rank(b.$2));
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
    final n = ctl.updateCount;
    return RefreshIndicator(
      onRefresh: _check,
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 4, 16, wide ? 24 : 96),
        children: [
          if (n > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
              child: Text(s.updates(n), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
            ),
          for (final (_, r) in sorted)
            _RepoCard(
              controller: ctl,
              repo: r,
              selected: wide && r.id == _selected,
              onTap: () => _open(r.id),
            ),
          if (wide)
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
  const _RepoCard({required this.controller, required this.repo, required this.selected, required this.onTap});

  final AppController controller;
  final TrackedRepo repo;
  final bool selected;
  final VoidCallback onTap;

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
                          Ltr(repo.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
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
