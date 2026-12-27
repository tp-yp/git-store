import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/github_api.dart';
import '../core/models.dart';
import 'strings.dart';
import 'widgets.dart';

/// Picks repositories out of a GitHub user's stars.
class StarredScreen extends StatefulWidget {
  const StarredScreen({super.key, required this.controller, this.category = ''});
  final AppController controller;
  final String category;

  @override
  State<StarredScreen> createState() => _StarredScreenState();
}

class _StarredScreenState extends State<StarredScreen> {
  final _user = TextEditingController();
  final _filter = TextEditingController();
  final Set<String> _picked = {};
  List<RepoInfo>? _repos;
  bool _loading = false;
  String? _error;

  /// While adding: how many were handled so far.
  int? _done;

  bool get _hasToken => widget.controller.settings.token.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (_hasToken) unawaited(Future.microtask(_load));
  }

  @override
  void dispose() {
    _user.dispose();
    _filter.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final s = S.of(context);
    final user = _user.text.trim().replaceFirst(RegExp(r'^(?:https?://)?(?:www\.)?github\.com/|^@'), '').split('/').first;
    if (user.isEmpty && !_hasToken) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repos = await widget.controller.service.api.starred(user);
      if (!mounted) return;
      setState(() {
        _repos = [
          for (final r in repos)
            if (widget.controller.find(r.id) == null) r,
        ];
        _picked.clear();
      });
    } on GitHubException catch (e) {
      if (mounted) {
        setState(() => _error = e.kind == ErrorKind.notFound ? s.userNotFound : s.error(e.kind.name, retryAt: e.retryAt));
      }
    } catch (_) {
      if (mounted) setState(() => _error = s.error(ErrorKind.server.name));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _add() async {
    final s = S.of(context);
    setState(() => _done = 0);
    final report = await widget.controller.addMany(
      [
        for (final r in _repos!)
          if (_picked.contains(r.id))
            TrackedRepo(
              owner: r.owner,
              name: r.name,
              description: r.description,
              avatarUrl: r.avatarUrl,
              category: widget.category,
            ),
      ],
      onProgress: (n) {
        if (mounted) setState(() => _done = n);
      },
    );
    if (!mounted) return;
    await showAddReport(context, s, report);
    if (mounted) Navigator.pop(context, report.added > 0);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = Theme.of(context).colorScheme;
    final want = _filter.text.trim().toLowerCase();
    final shown = [
      for (final r in _repos ?? const <RepoInfo>[])
        if (want.isEmpty || r.id.contains(want) || r.description.toLowerCase().contains(want)) r,
    ];
    final adding = _done != null;
    return Scaffold(
      appBar: AppBar(title: Text(s.starred)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _user,
                        autofocus: !_hasToken,
                        autocorrect: false,
                        enabled: !adding,
                        textDirection: TextDirection.ltr,
                        onSubmitted: (_) => _load(),
                        decoration: InputDecoration(
                          labelText: s.gitHubUser,
                          errorText: _error,
                          errorMaxLines: 3,
                          suffixIcon: IconButton(
                            tooltip: s.show,
                            icon: const Icon(Icons.search),
                            onPressed: _loading || adding ? null : _load,
                          ),
                        ),
                      ),
                      if ((_repos?.length ?? 0) > 8) ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: _filter,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(labelText: s.filter),
                        ),
                      ],
                    ],
                  ),
                ),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _repos != null && _repos!.isEmpty
                      ? Center(child: Text(s.noStarred))
                      : ListView.builder(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          itemCount: shown.length,
                          itemBuilder: (_, i) {
                            final r = shown[i];
                            return CheckboxListTile(
                              value: _picked.contains(r.id),
                              enabled: !adding,
                              onChanged: (v) => setState(() => v! ? _picked.add(r.id) : _picked.remove(r.id)),
                              title: Ltr('${r.owner}/${r.name}'),
                              subtitle: r.description.isEmpty
                                  ? null
                                  : Ltr(r.description, maxLines: 2, style: TextStyle(color: c.onSurfaceVariant)),
                            );
                          },
                        ),
                ),
                if (_picked.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: adding ? null : _add,
                        child: Text(adding ? s.addingOf(_done! + 1, _picked.length) : s.addCount(_picked.length)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showAddReport(BuildContext context, S s, AddReport report) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(s.addedCount(report.added)),
    content: SingleChildScrollView(
      child: Text(
        [
          if (report.added > 0) s.checkFiles,
          if (report.added == 0 && report.error == null && report.withoutReleases.isEmpty) s.allOnList,
          if (report.withoutReleases.isNotEmpty) s.withoutReleases(report.withoutReleases),
          if (report.error != null) s.error(report.error!.kind.name, retryAt: report.error!.retryAt),
          if (report.left > 0) s.leftOut(report.left),
        ].join('\n\n'),
      ),
    ),
    actions: [FilledButton(onPressed: () => Navigator.pop(context), child: Text(s.close))],
  ),
);
