import 'package:intl/intl.dart' as intl;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_controller.dart';
import '../core/asset_matcher.dart';
import '../core/models.dart';
import '../core/update_service.dart';
import '../platform/device.dart';
import 'asset_picker.dart';
import 'categories.dart';
import 'notes_section.dart';
import 'releases_screen.dart';
import 'strings.dart';
import 'widgets.dart';

class RepoDetail extends StatelessWidget {
  const RepoDetail({super.key, required this.controller, required this.repo, required this.onRemoved});

  final AppController controller;
  final TrackedRepo repo;
  final VoidCallback onRemoved;

  Future<void> _choose(BuildContext context) async {
    final asset = await pickAsset(context, repo, currentAsset(repo)?.name);
    if (asset != null) controller.chooseAsset(repo.id, asset);
  }

  Future<void> _remove(BuildContext context) async {
    final s = S.of(context);
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.removeAsk(repo.name)),
        content: Text(s.removeBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(s.cancel)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(s.removeShort)),
        ],
      ),
    );
    if (yes ?? false) {
      onRemoved();
      controller.removeRepo(repo.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = Theme.of(context).colorScheme;
    final release = repo.latest;
    final asset = currentAsset(repo);
    final status = statusOf(repo);
    final muted = TextStyle(color: c.onSurfaceVariant, height: 1.4);
    final downloadError = controller.downloadErrors[repo.id];
    final path = repo.downloadedPath;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 40),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RepoAvatar(repo, size: 64),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Ltr(repo.name, maxLines: 2, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600, height: 1.25)),
                  Ltr(repo.owner, style: muted),
                ],
              ),
            ),
            IconButton(
              tooltip: repo.favorite ? s.unfavorite : s.favorite,
              onPressed: () => controller.setFavorite({repo.id}, !repo.favorite),
              icon: Icon(repo.favorite ? Icons.star : Icons.star_border, color: repo.favorite ? c.tertiary : null),
            ),
            PopupMenuButton<VoidCallback>(
              tooltip: s.more,
              onSelected: (f) => f(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: () => launchUrl(Uri.parse(repo.url), mode: LaunchMode.externalApplication),
                  child: Text(s.openGitHub),
                ),
                if (isDesktop && path != null)
                  PopupMenuItem(value: () => revealInFolder(path), child: Text(s.showFolder)),
                if (asset != null)
                  PopupMenuItem(
                    value: () => controller.setInstalled(repo.id, status != RepoStatus.upToDate),
                    child: Text(status == RepoStatus.upToDate ? s.markNotInstalled : s.markInstalled),
                  ),
                PopupMenuItem(
                  value: () => controller.setArchived({repo.id}, !repo.archived),
                  child: Text(repo.archived ? s.fromArchive : s.toArchive),
                ),
                PopupMenuItem(value: () => _remove(context), child: Text(s.remove)),
              ],
            ),
          ],
        ),
        if (repo.description.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            repo.description,
            textDirection: intl.Bidi.detectRtlDirectionality(repo.description) ? TextDirection.rtl : TextDirection.ltr,
            style: muted.copyWith(fontSize: 15),
          ),
        ],
        const SizedBox(height: 20),
        if (repo.archived) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(color: c.surfaceContainerHighest, borderRadius: BorderRadius.circular(10)),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(s.inArchive, style: const TextStyle(height: 1.4)),
                TextButton(onPressed: () => controller.setArchived({repo.id}, false), child: Text(s.fromArchive)),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (repo.error != null) ...[
          ErrorNote(s.error(repo.error), onRetry: () => controller.refreshOne(repo.id)),
          const SizedBox(height: 16),
        ],
        if (downloadError != null) ...[
          ErrorNote(s.error(downloadError), onRetry: () => controller.download(repo.id)),
          const SizedBox(height: 16),
        ],
        if (release != null) ...[
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: c.surfaceContainerLow, borderRadius: BorderRadius.circular(14)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Ltr(release.tag, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
                    StatusChip(status),
                    if (release.prerelease) Text(s.prerelease, style: muted),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    if (release.publishedAt != null)
                      intl.DateFormat.yMMMMd(s.he ? 'he' : 'en').format(release.publishedAt!.toLocal()),
                    if (repo.installedKey != null && status != RepoStatus.upToDate)
                      s.installedVersion(tagOfKey(repo.installedKey!)),
                    s.lastChecked(repo.lastChecked),
                  ].join('  ·  '),
                  style: muted,
                ),
                const SizedBox(height: 16),
                if (asset == null)
                  Text(release.assets.isEmpty ? s.noAssets : s.noMatch, style: const TextStyle(height: 1.45))
                else
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s.file, style: muted.copyWith(fontSize: 12.5)),
                            Ltr(asset.name, maxLines: 2),
                            Text(formatSize(asset.size), style: muted.copyWith(fontSize: 13)),
                          ],
                        ),
                      ),
                      TextButton(onPressed: () => _choose(context), child: Text(s.change)),
                    ],
                  ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    RepoAction(
                      controller: controller,
                      repo: repo,
                      large: true,
                      onChoose: () => _choose(context),
                    ),
                    TextButton(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(builder: (_) => ReleasesScreen(controller: controller, id: repo.id)),
                      ),
                      child: Text(s.allReleases),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          title: Text(s.category),
          subtitle: Text(repo.category.isEmpty ? s.general : repo.category),
          trailing: TextButton(
            onPressed: () async {
              final to = await pickCategory(context, controller, current: repo.category);
              if (to != null) controller.setCategory({repo.id}, to);
            },
            child: Text(s.change),
          ),
        ),
        SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          title: Text(s.autoDownload),
          subtitle: Text(s.autoDownloadSub),
          value: repo.autoDownload,
          onChanged: (v) => controller.setAutoDownload(repo.id, v),
        ),
        if (controller.silentUpdates && (asset == null || extensionOf(asset.name) == '.apk'))
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            title: Text(s.autoInstall),
            subtitle: Text(s.autoInstallSub),
            value: repo.autoInstall,
            onChanged: (v) => controller.setAutoInstall(repo.id, v),
          ),
        SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          title: Text(s.notify),
          value: repo.notify,
          onChanged: (v) => controller.setNotify({repo.id}, v),
        ),
        SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          title: Text(s.includePre),
          value: repo.includePrerelease,
          onChanged: (v) => controller.setIncludePrerelease(repo.id, v),
        ),
        if (release != null) ...[
          const Divider(height: 36),
          NotesSection(key: ValueKey(repo.id), controller: controller, repo: repo),
        ],
      ],
    );
  }
}
