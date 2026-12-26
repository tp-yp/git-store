import 'dart:async';
import 'dart:io';

import 'package:intl/intl.dart' as intl;
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/models.dart';
import '../core/translator.dart';
import '../core/update_service.dart';
import 'release_notes.dart';
import 'strings.dart';
import 'widgets.dart';

/// All releases of a repository, to read about or go back to.
class ReleasesScreen extends StatefulWidget {
  const ReleasesScreen({super.key, required this.controller, required this.id});
  final AppController controller;
  final String id;

  @override
  State<ReleasesScreen> createState() => _ReleasesScreenState();
}

class _ReleasesScreenState extends State<ReleasesScreen> {
  AppController get _ctl => widget.controller;

  @override
  void initState() {
    super.initState();
    unawaited(Future.microtask(() => _ctl.loadHistory(widget.id)));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _ctl,
    builder: (context, _) {
      final s = S.of(context);
      final repo = _ctl.find(widget.id);
      final releases = _ctl.histories[widget.id];
      final error = _ctl.historyErrors[widget.id];
      final failed = _ctl.downloadErrors[widget.id];
      return Scaffold(
        appBar: AppBar(title: Text(s.allReleases)),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: repo == null
                  ? const SizedBox.shrink()
                  : releases == null && error == null
                  ? const CircularProgressIndicator()
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                      children: [
                        Text(
                          s.allReleasesHelp,
                          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.45),
                        ),
                        const SizedBox(height: 16),
                        if (error != null)
                          ErrorNote(
                            s.error(error.kind.name, retryAt: error.retryAt),
                            onRetry: () => _ctl.loadHistory(widget.id),
                          ),
                        if (failed != null) ...[ErrorNote(s.error(failed)), const SizedBox(height: 12)],
                        for (final r in releases ?? const <Release>[])
                          _ReleaseCard(key: ValueKey(r.tag), controller: _ctl, repo: repo, release: r),
                      ],
                    ),
            ),
          ),
        ),
      );
    },
  );
}

class _ReleaseCard extends StatefulWidget {
  const _ReleaseCard({super.key, required this.controller, required this.repo, required this.release});
  final AppController controller;
  final TrackedRepo repo;
  final Release release;

  @override
  State<_ReleaseCard> createState() => _ReleaseCardState();
}

class _ReleaseCardState extends State<_ReleaseCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = Theme.of(context).colorScheme;
    final muted = TextStyle(color: c.onSurfaceVariant, height: 1.4);
    final repo = widget.repo, release = widget.release;
    final asset = assetIn(repo, release);
    final key = asset == null ? null : versionKey(release, asset);
    final installed = key != null && repo.installedKey == key;
    final ready =
        key != null && repo.downloadedKey == key && repo.downloadedPath != null && File(repo.downloadedPath!).existsSync();
    final progress = widget.controller.downloads[repo.id];
    final here = progress?.tag == release.tag;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(color: c.surfaceContainerLow, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Ltr(release.tag, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                    Text(
                      [
                        if (release.publishedAt != null)
                          intl.DateFormat.yMMMMd(s.he ? 'he' : 'en').format(release.publishedAt!.toLocal()),
                        if (release.prerelease) s.prerelease,
                      ].join('  ·  '),
                      style: muted.copyWith(fontSize: 13),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              if (here) ...[
                SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(value: progress!.fraction, strokeWidth: 2.5),
                ),
                IconButton(
                  tooltip: s.cancel,
                  onPressed: () => widget.controller.cancelDownload(repo.id),
                  icon: const Icon(Icons.close),
                ),
              ] else if (installed)
                Text(s.installedNow, style: muted)
              else if (asset == null)
                Text(s.noFileHere, style: muted)
              else if (ready)
                FilledButton(
                  onPressed: () => openRepoFile(context, widget.controller, repo.id),
                  child: Text(s.install),
                )
              else
                FilledButton.tonal(
                  onPressed: progress != null
                      ? null
                      : () => widget.controller.download(repo.id, version: release),
                  child: Text(s.download),
                ),
            ],
          ),
          if (cleanNotes(release.notes).isNotEmpty) ...[
            TextButton(
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              onPressed: () => setState(() => _open = !_open),
              child: Text(_open ? s.hideNotes : s.showNotes),
            ),
            if (_open)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: ReleaseNotes(notes: release.notes, repoUrl: repo.url),
              ),
          ],
        ],
      ),
    );
  }
}
