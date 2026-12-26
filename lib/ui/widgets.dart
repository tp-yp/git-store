import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/github_api.dart';
import '../core/models.dart';
import '../core/update_service.dart';
import '../platform/device.dart';
import 'strings.dart';

/// File names and version numbers read left to right in either language.
class Ltr extends StatelessWidget {
  const Ltr(this.text, {super.key, this.style, this.maxLines = 1});
  final String text;
  final TextStyle? style;
  final int maxLines;

  @override
  Widget build(BuildContext context) => Text(
    text,
    textDirection: TextDirection.ltr,
    textAlign: Directionality.of(context) == TextDirection.rtl ? TextAlign.right : TextAlign.left,
    maxLines: maxLines,
    overflow: TextOverflow.ellipsis,
    style: style,
  );
}

class RepoAvatar extends StatelessWidget {
  const RepoAvatar(this.repo, {super.key, this.size = 46});
  final TrackedRepo repo;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final letter = Container(
      color: scheme.primaryContainer,
      alignment: Alignment.center,
      child: Text(
        repo.name.characters.first.toUpperCase(),
        style: TextStyle(fontSize: size * .45, fontWeight: FontWeight.w600, color: scheme.onPrimaryContainer),
      ),
    );
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * .24),
        child: SizedBox.square(
          dimension: size,
          child: repo.avatarUrl.isEmpty
              ? letter
              : Image.network(repo.avatarUrl, fit: BoxFit.cover, cacheWidth: 160, errorBuilder: (_, _, _) => letter),
        ),
      ),
    );
  }
}

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final RepoStatus status;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = Theme.of(context).colorScheme;
    final (text, bg, fg) = switch (status) {
      RepoStatus.unknown => (s.chipUnknown, c.surfaceContainerHighest, c.onSurfaceVariant),
      RepoStatus.needsChoice => (s.chipChoose, c.errorContainer, c.onErrorContainer),
      RepoStatus.available => (s.chipNew, c.primaryContainer, c.onPrimaryContainer),
      RepoStatus.updateAvailable => (s.chipUpdate, c.tertiary, c.onTertiary),
      RepoStatus.downloaded => (s.chipReady, c.tertiary, c.onTertiary),
      RepoStatus.upToDate => (s.chipCurrent, c.surfaceContainerHighest, c.onSurfaceVariant),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text(text, style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w500)),
    );
  }
}

/// The one thing to do next with a repository: download, install or wait.
class RepoAction extends StatelessWidget {
  const RepoAction({super.key, required this.controller, required this.repo, this.large = false, this.onChoose});

  final AppController controller;
  final TrackedRepo repo;
  final bool large;
  final VoidCallback? onChoose;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final progress = controller.downloads[repo.id];
    if (progress != null) {
      final f = progress.fraction;
      final percent = f == null ? '' : '${(f * 100).floor()}%';
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (large) ...[
            SizedBox(
              width: 180,
              child: LinearProgressIndicator(value: f, minHeight: 8, borderRadius: BorderRadius.circular(4)),
            ),
            const SizedBox(width: 12),
          ],
          Text(percent, style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
          IconButton(
            tooltip: s.cancel,
            onPressed: () => controller.cancelDownload(repo.id),
            icon: const Icon(Icons.close),
          ),
        ],
      );
    }
    final status = statusOf(repo);
    final apkOrSetup = RegExp(r'\.(apk|exe|msi|msix|deb|rpm|appimage)$', caseSensitive: false)
        .hasMatch(currentAsset(repo)?.name ?? '');
    void download() => controller.download(repo.id);
    return switch (status) {
      RepoStatus.available => FilledButton.tonal(onPressed: download, child: Text(s.download)),
      RepoStatus.updateAvailable => FilledButton(onPressed: download, child: Text(s.update)),
      RepoStatus.downloaded => FilledButton(
        onPressed: () => openRepoFile(context, controller, repo.id),
        child: Text(apkOrSetup ? s.install : s.open),
      ),
      RepoStatus.needsChoice when onChoose != null && repo.latest!.assets.isNotEmpty =>
        FilledButton.tonal(onPressed: onChoose, child: Text(s.chooseFile)),
      _ => const SizedBox.shrink(),
    };
  }
}

Future<void> openRepoFile(BuildContext context, AppController controller, String id) async {
  final s = S.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final result = await controller.install(id);
  switch (result) {
    case OpenResult.opened || OpenResult.installed:
      break;
    case OpenResult.cancelled:
      messenger.showSnackBar(SnackBar(content: Text(s.cancelledInstall)));
    case OpenResult.olderThanInstalled || OpenResult.conflict:
      if (!context.mounted) return;
      final older = result == OpenResult.olderThanInstalled;
      final remove = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(older ? s.olderTitle : s.conflictTitle),
          content: Text(older ? s.olderBody : s.conflictBody),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(s.cancel)),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(s.removeApp)),
          ],
        ),
      );
      if (remove ?? false) await controller.removeInstalled(id);
    case OpenResult.needsPermission:
      messenger.showSnackBar(SnackBar(content: Text(s.allowInstall)));
    case OpenResult.failed:
      messenger.showSnackBar(SnackBar(content: Text(s.openFailed)));
  }
}

class ErrorNote extends StatelessWidget {
  const ErrorNote(this.text, {super.key, this.onRetry});
  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(color: c.errorContainer, borderRadius: BorderRadius.circular(10)),
      child: Row(
        children: [
          Expanded(child: Text(text, style: TextStyle(color: c.onErrorContainer, height: 1.4))),
          if (onRetry != null) TextButton(onPressed: onRetry, child: Text(S.of(context).retry)),
        ],
      ),
    );
  }
}

void showGitHubError(BuildContext context, GitHubException e) => ScaffoldMessenger.of(context)
    .showSnackBar(SnackBar(content: Text(S.of(context).error(e.kind.name, retryAt: e.retryAt))));
