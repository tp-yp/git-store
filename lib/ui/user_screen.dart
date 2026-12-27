import 'dart:async';

import 'package:intl/intl.dart' as intl;
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/github_api.dart';
import '../core/models.dart';
import '../core/repo_link.dart';
import '../core/translator.dart';
import 'add_screen.dart';
import 'release_notes.dart';
import 'strings.dart';
import 'widgets.dart';

/// Finds a GitHub user and shows the newest release of each of their
/// repositories. Closes with true when something was added.
class UserScreen extends StatefulWidget {
  const UserScreen({super.key, required this.controller, this.user = '', this.category = ''});
  final AppController controller;

  /// Shown right away, without searching.
  final String user;
  final String category;

  @override
  State<UserScreen> createState() => _UserScreenState();
}

class _UserScreenState extends State<UserScreen> {
  /// Every repository costs one request, and there are 60 an hour without a token.
  static const _batch = 10;

  late final _text = TextEditingController(text: widget.user);
  List<GitHubUser>? _users;
  String? _user;
  List<RepoInfo> _repos = const [];
  int _checked = 0;
  final List<(RepoInfo, Release)> _releases = [];
  bool _busy = false;
  bool _added = false;
  String? _error;

  GitHubApi get _api => widget.controller.service.api;

  @override
  void initState() {
    super.initState();
    if (widget.user.isNotEmpty) unawaited(Future.microtask(() => _show(widget.user)));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() work) async {
    final s = S.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
    } on GitHubException catch (e) {
      _error = e.kind == ErrorKind.notFound ? s.userNotFound : s.error(e.kind.name, retryAt: e.retryAt);
    } catch (_) {
      _error = s.error(ErrorKind.server.name);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _search() async {
    final text = _text.text.trim();
    if (text.isEmpty || _busy) return;
    if (parseUserLink(text) case final user?) return _show(user);
    await _run(() async {
      _user = null;
      _users = null;
      _users = await _api.searchUsers(text);
    });
  }

  Future<void> _show(String user) => _run(() async {
    setState(() {
      _user = user;
      _repos = const [];
      _checked = 0;
      _releases.clear();
    });
    _repos = await _api.reposOf(user);
    await _checkBatch();
  });

  Future<void> _checkBatch() async {
    final next = _repos.skip(_checked).take(_batch).toList();
    for (var i = 0; i < next.length; i += 5) {
      final part = next.skip(i).take(5).toList();
      final found = await Future.wait([for (final r in part) _newest(r)]);
      if (!mounted) return;
      setState(() {
        _checked += part.length;
        for (final (n, release) in found.indexed) {
          if (release != null) _releases.add((part[n], release));
        }
      });
    }
  }

  Future<Release?> _newest(RepoInfo r) async {
    try {
      return await _api.newestRelease(r.owner, r.name);
    } on GitHubException catch (e) {
      // One blocked repository must not hide the others.
      if (e.kind == ErrorKind.notFound) return null;
      rethrow;
    }
  }

  Future<void> _add(RepoInfo r) async {
    final id = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            AddScreen(controller: widget.controller, link: '${r.owner}/${r.name}', category: widget.category),
      ),
    );
    if (id != null && mounted) setState(() => _added = true);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final muted = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.4);
    return PopScope<bool>(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) Navigator.pop(context, _added);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(s.userReleases)),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  TextField(
                    controller: _text,
                    autofocus: widget.user.isEmpty,
                    autocorrect: false,
                    textDirection: TextDirection.ltr,
                    onSubmitted: (_) => _search(),
                    decoration: InputDecoration(
                      labelText: s.userSearch,
                      errorText: _error,
                      errorMaxLines: 3,
                      suffixIcon: IconButton(
                        tooltip: s.find,
                        icon: const Icon(Icons.search),
                        onPressed: _busy ? null : _search,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (_user == null) ...[
                    if (_users?.isEmpty ?? false) Text(s.noUsers, style: muted),
                    for (final u in _users ?? const <GitHubUser>[])
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                        leading: RepoAvatar(TrackedRepo(owner: u.login, name: u.login, avatarUrl: u.avatarUrl), size: 38),
                        title: Ltr(u.login),
                        onTap: _busy ? null : () => _show(u.login),
                      ),
                  ] else ...[
                    Row(
                      children: [
                        Expanded(
                          child: Ltr(_user!, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                        ),
                        if (_users != null)
                          TextButton(onPressed: _busy ? null : () => setState(() => _user = null), child: Text(s.back)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    for (final (r, release) in _releases)
                      _UserRelease(
                        key: ValueKey(r.id),
                        repo: r,
                        release: release,
                        onList: widget.controller.find(r.id) != null,
                        onAdd: () => _add(r),
                      ),
                    if (!_busy && _error == null && _releases.isEmpty) Text(s.noUserReleases, style: muted),
                    if (_repos.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(s.checkedOf(_checked, _repos.length), style: muted),
                      ),
                    if (!_busy && _checked < _repos.length)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: FilledButton.tonal(onPressed: () => _run(_checkBatch), child: Text(s.checkMore)),
                      ),
                  ],
                  if (_busy)
                    const Padding(
                      padding: EdgeInsets.all(20),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _UserRelease extends StatefulWidget {
  const _UserRelease({super.key, required this.repo, required this.release, required this.onList, required this.onAdd});
  final RepoInfo repo;
  final Release release;
  final bool onList;
  final VoidCallback onAdd;

  @override
  State<_UserRelease> createState() => _UserReleaseState();
}

class _UserReleaseState extends State<_UserRelease> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = Theme.of(context).colorScheme;
    final muted = TextStyle(color: c.onSurfaceVariant, height: 1.4);
    final repo = widget.repo, release = widget.release;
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
                    Ltr(repo.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    Text(
                      [
                        '\u2066${release.tag}\u2069',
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
              if (widget.onList)
                Text(s.onList, style: muted)
              else
                FilledButton.tonal(onPressed: widget.onAdd, child: Text(s.add)),
            ],
          ),
          if (repo.description.isNotEmpty) ...[
            const SizedBox(height: 6),
            Ltr(repo.description, maxLines: 2, style: muted),
          ],
          if (cleanNotes(release.notes).isNotEmpty) ...[
            TextButton(
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              onPressed: () => setState(() => _open = !_open),
              child: Text(_open ? s.hideNotes : s.showNotes),
            ),
            if (_open)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: ReleaseNotes(notes: release.notes, repoUrl: 'https://github.com/${repo.owner}/${repo.name}'),
              ),
          ],
        ],
      ),
    );
  }
}
