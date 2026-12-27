import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'asset_matcher.dart';
import 'downloader.dart';
import 'github_api.dart';
import 'models.dart';
import 'store.dart';

enum RepoStatus { unknown, needsChoice, available, updateAvailable, downloaded, upToDate }

/// The user's file in any release of the repository.
ReleaseAsset? assetIn(TrackedRepo r, Release release) =>
    matchAsset(release: release, chosenAsset: r.chosenAsset, chosenTag: r.chosenTag);

ReleaseAsset? currentAsset(TrackedRepo r) => r.latest == null ? null : assetIn(r, r.latest!);

/// The tag the user has: installed, or at least downloaded before this one.
String? currentTag(TrackedRepo r) {
  if (r.installedKey != null) return tagOfKey(r.installedKey!);
  final tag = r.downloadedKey == null ? null : tagOfKey(r.downloadedKey!);
  return tag == r.latest?.tag ? null : tag;
}

/// What came out after the user's version, newest first. Empty when that is not
/// known, or when there is nothing between it and the newest release.
List<Release> releasesSince(TrackedRepo r, List<Release> history) {
  final have = currentTag(r);
  final from = history.indexWhere((x) => x.tag == r.latest?.tag);
  final to = history.indexWhere((x) => x.tag == have);
  return have == null || from < 0 || to <= from + 1 ? const [] : history.sublist(from, to);
}

RepoStatus statusOf(TrackedRepo r) {
  final release = r.latest;
  if (release == null) return RepoStatus.unknown;
  final asset = currentAsset(r);
  if (asset == null) return RepoStatus.needsChoice;
  final key = versionKey(release, asset);
  if (r.installedKey == key) return RepoStatus.upToDate;
  if (r.downloadedKey == key && r.downloadedPath != null && File(r.downloadedPath!).existsSync()) {
    return RepoStatus.downloaded;
  }
  // Someone who already got an earlier version is being offered an update, even
  // if they never told the app that they installed it.
  final hadEarlier = r.installedKey != null || (r.downloadedKey != null && r.downloadedKey != key);
  return hadEarlier ? RepoStatus.updateAvailable : RepoStatus.available;
}

class CheckResult {
  /// Repositories whose chosen file is new since the user was last told.
  final List<TrackedRepo> fresh = [];
  GitHubException? firstError;
}

/// The check and download logic, shared by the UI and the background worker.
class UpdateService {
  UpdateService({required this.store, required this.client, required this.downloadRoot});

  final Store store;
  final http.Client client;
  final Directory downloadRoot;

  GitHubApi get api => GitHubApi(client, token: store.read().settings.token);

  Future<CheckResult> checkAll() async {
    final result = CheckResult();
    final gh = api;
    for (final repo in store.read().repos) {
      if (repo.archived) continue;
      try {
        final fresh = await _check(gh, repo);
        if (fresh != null) result.fresh.add(fresh);
      } on GitHubException catch (e) {
        result.firstError ??= e;
        // The remaining requests would fail the same way.
        if (e.kind == ErrorKind.rateLimited || e.kind == ErrorKind.offline || e.kind == ErrorKind.badToken) break;
      }
    }
    return result;
  }

  Future<TrackedRepo?> checkOne(String id) async {
    final repo = store.read().find(id);
    return repo == null ? null : _check(api, repo);
  }

  /// Returns the repository when it has a file the user has not heard about.
  Future<TrackedRepo?> _check(GitHubApi gh, TrackedRepo repo) async {
    try {
      final release = await gh.latestRelease(
        repo.owner,
        repo.name,
        includePrerelease: repo.includePrerelease,
      );
      TrackedRepo? fresh;
      store.editRepo(repo.id, (r) {
        r
          ..latest = release
          ..lastChecked = DateTime.now()
          ..error = null;
        final asset = currentAsset(r);
        if (asset == null) return;
        final key = versionKey(release, asset);
        if (r.notifiedKey != key) {
          r.notifiedKey = key;
          if (!r.archived) fresh = r;
        }
      });
      return fresh;
    } on GitHubException catch (e) {
      store.editRepo(repo.id, (r) => r.error = e.kind.name);
      rethrow;
    } catch (_) {
      // A response in an unexpected shape must not stop the other repositories.
      store.editRepo(repo.id, (r) => r.error = ErrorKind.server.name);
      throw GitHubException(ErrorKind.server);
    }
  }

  /// Repositories set to download on their own whose newest file is missing.
  List<TrackedRepo> pendingAutoDownloads() => [
    for (final r in store.read().repos)
      if (r.autoDownload &&
          !r.archived &&
          !_skipped(r) &&
          const {RepoStatus.available, RepoStatus.updateAvailable}.contains(statusOf(r)))
        r,
  ];

  /// The user went back from this very version.
  static bool _skipped(TrackedRepo r) {
    final asset = currentAsset(r);
    return asset != null && r.skippedKey == versionKey(r.latest!, asset);
  }

  /// Downloaded updates that may be installed without asking, each tried once.
  List<TrackedRepo> pendingAutoInstalls() => [
    for (final r in store.read().repos)
      if (r.autoInstall && !r.archived && statusOf(r) == RepoStatus.downloaded && r.autoInstallTried != r.downloadedKey) r,
  ];

  Directory folderFor(TrackedRepo r) =>
      Directory(p.join(downloadRoot.path, safeFileName('${r.owner}-${r.name}')));

  /// True while another isolate is writing this file.
  bool isBusyElsewhere(TrackedRepo r) {
    final asset = currentAsset(r);
    if (asset == null) return false;
    final part = File(p.join(folderFor(r).path, '.${asset.id}.part')).statSync();
    return part.type != FileSystemEntityType.notFound &&
        DateTime.now().difference(part.modified) < const Duration(seconds: 20);
  }

  Future<File?> download(
    String id, {
    Release? version,
    void Function(int received, int total)? onProgress,
    CancelToken? cancel,
  }) async {
    final data = store.read();
    final repo = data.find(id);
    final latest = repo?.latest;
    final release = version ?? latest;
    final asset = repo == null || release == null ? null : assetIn(repo, release);
    if (repo == null || release == null || asset == null) return null;
    final file = await Downloader(client, token: data.settings.token)
        .download(asset, folderFor(repo), onProgress: onProgress, cancel: cancel);
    final newestAsset = currentAsset(repo);
    final newest = newestAsset == null ? null : versionKey(latest!, newestAsset);
    final older = release.tag != latest?.tag;
    String? previous;
    store.editRepo(id, (r) {
      previous = r.downloadedPath;
      r
        ..downloadedKey = versionKey(release, asset)
        ..downloadedPath = file.path
        ..skippedKey = older ? newest : null
        ..packageName = null
        ..packageVersionCode = null;
    });
    if (data.settings.deleteOld && previous != null && !p.equals(previous!, file.path)) {
      try {
        File(previous!).deleteSync();
      } on FileSystemException {
        // Already gone, or in use: not worth failing a finished download.
      }
    }
    return file;
  }
}
