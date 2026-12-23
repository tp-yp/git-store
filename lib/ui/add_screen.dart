import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/asset_matcher.dart';
import '../core/github_api.dart';
import '../core/models.dart';
import '../core/repo_link.dart';
import '../core/update_service.dart';
import '../platform/device.dart';
import 'asset_picker.dart';
import 'strings.dart';
import 'widgets.dart';

class AddScreen extends StatefulWidget {
  const AddScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<AddScreen> createState() => _AddScreenState();
}

class _AddScreenState extends State<AddScreen> {
  final _link = TextEditingController();
  bool _busy = false;
  bool _forcedPrerelease = false;
  String? _error;
  TrackedRepo? _found;
  ReleaseAsset? _choice;

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    final s = S.of(context);
    final parsed = parseRepoLink(_link.text);
    if (parsed == null) return setState(() => _error = s.linkInvalid);
    setState(() {
      _busy = true;
      _error = null;
      _found = null;
      _choice = null;
    });
    try {
      final api = widget.controller.service.api;
      final info = await api.repo(parsed.owner, parsed.name);
      final repo = TrackedRepo(
        owner: info.owner,
        name: info.name,
        description: info.description,
        avatarUrl: info.avatarUrl,
      );
      if (widget.controller.find(repo.id) != null) {
        if (mounted) setState(() => _error = s.alreadyAdded);
        return;
      }
      var forced = false;
      try {
        repo.latest = await api.latestRelease(repo.owner, repo.name);
      } on GitHubException catch (e) {
        if (e.kind != ErrorKind.noReleases) rethrow;
        repo.latest = await api.latestRelease(repo.owner, repo.name, includePrerelease: true);
        repo.includePrerelease = forced = true;
      }
      repo.lastChecked = DateTime.now();
      if (!mounted) return;
      final best = sortForDevice(repo.latest!.assets, deviceOs, deviceArch).firstOrNull;
      setState(() {
        _found = repo;
        _forcedPrerelease = forced;
        _choice = best != null && suitability(best.name, deviceOs, deviceArch) > 0 ? best : null;
      });
    } on GitHubException catch (e) {
      if (mounted) setState(() => _error = s.error(e.kind.name, retryAt: e.retryAt));
    } catch (_) {
      if (mounted) setState(() => _error = s.error(ErrorKind.server.name));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _add() {
    final repo = _found!
      ..chosenAsset = _choice!.name
      ..chosenTag = _found!.latest!.tag;
    repo.notifiedKey = versionKey(repo.latest!, currentAsset(repo)!);
    widget.controller.addRepo(repo);
    Navigator.pop(context, repo.id);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = Theme.of(context).colorScheme;
    final repo = _found;
    return Scaffold(
      appBar: AppBar(title: Text(s.addRepo)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                TextField(
                  controller: _link,
                  autofocus: true,
                  textDirection: TextDirection.ltr,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  onSubmitted: (_) => _busy ? null : _find(),
                  decoration: InputDecoration(
                    labelText: s.linkLabel,
                    hintText: 'https://github.com/owner/name',
                    hintTextDirection: TextDirection.ltr,
                    errorText: _error,
                    errorMaxLines: 3,
                    suffixIcon: IconButton(
                      tooltip: s.paste,
                      icon: const Icon(Icons.content_paste),
                      onPressed: () async {
                        final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
                        if (text != null && mounted) _link.text = text.trim();
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: _busy ? null : _find,
                  child: _busy
                      ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
                      : Text(s.find),
                ),
                if (repo != null) ...[
                  const SizedBox(height: 28),
                  Row(
                    children: [
                      RepoAvatar(repo),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Ltr(repo.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                            Ltr(repo.latest!.tag, style: TextStyle(color: c.onSurfaceVariant)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (_forcedPrerelease) ...[const SizedBox(height: 12), Text(s.onlyPrerelease)],
                  const SizedBox(height: 22),
                  Text(s.chooseFile, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(s.chooseFileHint, style: TextStyle(color: c.onSurfaceVariant, height: 1.4)),
                  const SizedBox(height: 6),
                  AssetPicker(
                    key: ValueKey(repo.id),
                    assets: repo.latest!.assets,
                    selected: _choice?.name,
                    onSelect: (a) => setState(() => _choice = a),
                  ),
                  const Divider(height: 28),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.autoDownload),
                    subtitle: Text(s.autoDownloadSub),
                    value: repo.autoDownload,
                    onChanged: (v) => setState(() => repo.autoDownload = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.notify),
                    value: repo.notify,
                    onChanged: (v) => setState(() => repo.notify = v),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: _choice == null ? null : _add, child: Text(s.add)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
