import 'dart:async';
import 'dart:io';

import 'package:apk_installer/apk_installer.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'core/asset_matcher.dart';
import 'core/backup.dart';
import 'core/downloader.dart';
import 'core/github_api.dart';
import 'core/models.dart';
import 'core/store.dart';
import 'core/translator.dart';
import 'core/update_service.dart';
import 'platform/background.dart';
import 'platform/desktop.dart' as desktop;
import 'platform/device.dart';
import 'platform/notifier.dart';
import 'ui/strings.dart';

class DownloadProgress {
  DownloadProgress(this.tag);

  final String? tag;
  int received = 0;
  int total = 0;
  final cancel = CancelToken();
  double? get fraction => total > 0 ? received / total : null;
}

/// What came of adding several repositories at once.
class AddReport {
  int added = 0;
  final List<String> withoutReleases = [];

  /// Why it stopped early, if it did, and how many were left out because of it.
  GitHubException? error;
  int left = 0;
}

class AppController extends ChangeNotifier {
  AppController(this.service, this.notifier) : _data = service.store.read();

  final UpdateService service;
  final Notifier notifier;

  StoreData _data;
  DateTime? _seenModified;
  Timer? _checkTimer;
  Timer? _watchTimer;

  bool checking = false;

  /// Android: null until known, and on a computer.
  bool? batteryUnrestricted;
  final Map<String, DownloadProgress> downloads = {};
  final Map<String, String> downloadErrors = {};
  final Set<String> translating = {};

  /// Releases of a repository, newest first, once they were asked for.
  final Map<String, List<Release>> histories = {};
  final Map<String, GitHubException> historyErrors = {};
  final Set<String> _loadingHistory = {};

  /// Android 12 and later can update apps without asking.
  bool silentUpdates = false;
  final Map<String, TranslateError> translateErrors = {};

  AppSettings get settings => _data.settings;
  List<TrackedRepo> get repos => _data.repos;
  S get strings => S(settings.language == 'he');
  TrackedRepo? find(String id) => _data.find(id);
  List<String> get categories => _data.categories;

  bool hasUpdate(TrackedRepo r) =>
      !r.archived && const {RepoStatus.updateAvailable, RepoStatus.downloaded}.contains(statusOf(r));

  void _reload() {
    _data = service.store.read();
    _seenModified = service.store.modified;
    notifyListeners();
  }

  Future<void> start() async {
    _reload();
    _applySchedule();
    if (Platform.isAndroid) {
      silentUpdates = await canUpdateSilently();
      // The background worker changes the same file while the app is open.
      _watchTimer = Timer.periodic(const Duration(seconds: 4), (_) {
        if (service.store.modified != _seenModified) _reload();
      });
    }
    await resumed();
  }

  @override
  void dispose() {
    _checkTimer?.cancel();
    _watchTimer?.cancel();
    super.dispose();
  }

  /// The app came to the front: refresh what may have changed meanwhile.
  Future<void> resumed() async {
    await syncInstalled();
    if (Platform.isAndroid) batteryUnrestricted = await isBatteryUnrestricted();
    final newest = repos.map((r) => r.lastChecked).nonNulls.fold<DateTime?>(
      null,
      (a, b) => a == null || b.isAfter(a) ? b : a,
    );
    if (repos.isNotEmpty &&
        (newest == null || DateTime.now().difference(newest) > const Duration(minutes: 30))) {
      await checkAll();
    } else {
      _reload();
      _startAutoDownloads();
    }
  }

  void _applySchedule() {
    _checkTimer?.cancel();
    if (isDesktop) {
      _checkTimer = Timer.periodic(Duration(hours: settings.checkHours), (_) => checkAll(announce: true));
    }
    unawaited(syncSchedule(settings));
  }

  /// Returns what was found, or null when a check was already running.
  Future<CheckResult?> checkAll({bool announce = false}) async {
    if (checking) return null;
    checking = true;
    notifyListeners();
    try {
      final result = await service.checkAll();
      _reload();
      if (announce) {
        for (final r in result.fresh) {
          if (!r.autoDownload) await notifier.newRelease(r, strings, downloaded: false);
        }
      }
      _startAutoDownloads(announce: announce);
      return result;
    } finally {
      checking = false;
      notifyListeners();
    }
  }

  void _startAutoDownloads({bool announce = false}) {
    final pending = service.pendingAutoDownloads();
    if (pending.isEmpty && !(Platform.isAndroid && service.pendingAutoInstalls().isNotEmpty)) return;
    if (Platform.isAndroid) {
      // The system worker honours the Wi-Fi setting and survives leaving the app.
      unawaited(scheduleAutoDownload(settings));
      return;
    }
    unawaited(() async {
      for (final r in pending) {
        final ok = await download(r.id);
        final done = find(r.id);
        if (ok && announce && done != null) await notifier.newRelease(done, strings, downloaded: true);
      }
    }());
  }

  /// Downloads the newest release, or an earlier [version].
  Future<bool> download(String id, {Release? version}) async {
    if (downloads.containsKey(id)) return false;
    final progress = downloads[id] = DownloadProgress((version ?? find(id)?.latest)?.tag);
    downloadErrors.remove(id);
    notifyListeners();
    var lastTick = DateTime.now();
    try {
      final file = await service.download(
        id,
        version: version,
        cancel: progress.cancel,
        onProgress: (received, total) {
          progress
            ..received = received
            ..total = total;
          final now = DateTime.now();
          if (now.difference(lastTick) > const Duration(milliseconds: 120)) {
            lastTick = now;
            notifyListeners();
          }
        },
      );
      return file != null;
    } on DownloadCancelled {
      return false;
    } on GitHubException catch (e) {
      downloadErrors[id] = e.kind.name;
      return false;
    } finally {
      downloads.remove(id);
      _reload();
    }
  }

  void cancelDownload(String id) => downloads[id]?.cancel.cancelled = true;

  Future<OpenResult> install(String id) async {
    final path = find(id)?.downloadedPath;
    if (path == null) return OpenResult.failed;
    final apk = Platform.isAndroid ? await readApk(path) : null;
    if (apk != null) {
      service.store.editRepo(id, (r) {
        r
          ..packageName = apk.package
          ..packageVersionCode = apk.version;
      });
      final have = await installedVersionOf(apk.package);
      if (have != null && have > apk.version) return OpenResult.olderThanInstalled;
    }
    final result = await openDownloaded(path);
    // Android reports the truth later (syncInstalled). A computer does not
    // tell, so opening the installer counts, and the menu can undo it.
    if (result == OpenResult.installed || (result == OpenResult.opened && apk == null)) {
      service.store.editRepo(id, (r) => r.installedKey = r.downloadedKey);
    }
    _reload();
    return result;
  }

  Future<void> removeInstalled(String id) async {
    final package = find(id)?.packageName;
    if (package != null) await uninstall(package);
  }

  /// Android: compares each downloaded APK with what is really installed.
  Future<void> syncInstalled() async {
    if (!Platform.isAndroid) return;
    for (final r in repos.toList()) {
      final package = r.packageName, wanted = r.packageVersionCode, key = r.downloadedKey;
      if (package == null || wanted == null || key == null) continue;
      final installed = await installedVersionOf(package);
      service.store.editRepo(r.id, (x) {
        if (installed == null) {
          x.installedKey = null;
        } else if (installed == wanted || (installed > wanted && tagOfKey(key) == x.latest?.tag)) {
          x.installedKey = key;
        }
      });
    }
    _reload();
  }

  void setInstalled(String id, bool installed) => _editRepo(id, (r) {
    final asset = currentAsset(r);
    r.installedKey = installed && asset != null ? versionKey(r.latest!, asset) : null;
  });

  void _editRepo(String id, void Function(TrackedRepo) change) {
    service.store.editRepo(id, change);
    _reload();
  }

  void _editRepos(Set<String> ids, void Function(TrackedRepo) change) {
    service.store.edit((d) => d.repos.where((r) => ids.contains(r.id)).forEach(change));
    _reload();
  }

  void setFavorite(Set<String> ids, bool on) => _editRepos(ids, (r) => r.favorite = on);
  void setNotify(Set<String> ids, bool on) => _editRepos(ids, (r) => r.notify = on);

  /// An empty [category] is "general".
  void setCategory(Set<String> ids, String category) => _editRepos(ids, (r) => r.category = category);

  /// What was missed while a repository was archived is checked when it returns.
  Future<void> setArchived(Set<String> ids, bool on) async {
    if (on) ids.forEach(cancelDownload);
    _editRepos(ids, (r) => r.archived = on);
    if (on) return;
    for (final id in ids) {
      await refreshOne(id);
    }
    _startAutoDownloads();
  }

  void addCategory(String name) {
    service.store.edit((d) {
      if (!d.categories.contains(name)) d.categories.add(name);
    });
    _reload();
  }

  void renameCategory(String from, String to) {
    service.store.edit((d) {
      final i = d.categories.indexOf(from);
      if (i < 0) return;
      d.categories[i] = to;
      d.repos.where((r) => r.category == from).forEach((r) => r.category = to);
    });
    _reload();
  }

  /// Its repositories go back to "general".
  void removeCategory(String name) {
    service.store.edit((d) {
      d.categories.remove(name);
      d.repos.where((r) => r.category == name).forEach((r) => r.category = '');
    });
    _reload();
  }

  void addRepo(TrackedRepo repo) {
    service.store.edit((d) {
      if (d.find(repo.id) == null) d.repos.add(repo);
    });
    _reload();
    if (repo.autoDownload) _startAutoDownloads();
  }

  /// Android: whether to explain and ask for what background checks need. Waits
  /// for the first repository, when the reason is clear.
  bool get shouldAskPermissions =>
      Platform.isAndroid && repos.isNotEmpty && settings.background && !settings.permissionsAsked;

  void removeRepo(String id) {
    cancelDownload(id);
    service.store.edit((d) => d.repos.removeWhere((r) => r.id == id));
    _reload();
  }

  void chooseAsset(String id, ReleaseAsset asset) {
    _editRepo(id, (r) {
      r
        ..chosenAsset = asset.name
        ..chosenTag = r.latest!.tag
        // Picking a file is not a new release.
        ..notifiedKey = versionKey(r.latest!, asset);
    });
    _startAutoDownloads();
  }

  void setAutoDownload(String id, bool on) {
    _editRepo(id, (r) {
      r.autoDownload = on;
      if (on) r.skippedKey = null;
      if (!on) r.autoInstall = false;
    });
    if (on) _startAutoDownloads();
  }

  /// Android: also turns on what it depends on.
  Future<void> setAutoInstall(String id, bool on) async {
    _editRepo(id, (r) {
      r.autoInstall = on;
      if (!on) return;
      r
        ..autoDownload = true
        ..skippedKey = null
        ..autoInstallTried = null;
    });
    if (!on) return;
    _startAutoDownloads();
    if (!await installingAllowed()) await askInstallingAllowed();
  }

  /// Whether the notes of skipped releases are still to be fetched.
  bool wantsHistory(TrackedRepo r) =>
      const {RepoStatus.updateAvailable, RepoStatus.downloaded}.contains(statusOf(r)) &&
      currentTag(r) != null &&
      currentTag(r) != r.latest!.tag &&
      !historyErrors.containsKey(r.id) &&
      !(histories[r.id]?.any((x) => x.tag == r.latest!.tag) ?? false);

  Future<void> loadHistory(String id) async {
    final r = find(id);
    if (r == null || !_loadingHistory.add(id)) return;
    historyErrors.remove(id);
    try {
      histories[id] = await service.api.releases(r.owner, r.name, includePrerelease: r.includePrerelease);
    } on GitHubException catch (e) {
      historyErrors[id] = e;
    } catch (_) {
      historyErrors[id] = GitHubException(ErrorKind.server);
    } finally {
      _loadingHistory.remove(id);
      notifyListeners();
    }
  }

  List<Release> skippedReleases(TrackedRepo r) => releasesSince(r, histories[r.id] ?? const []);

  /// The notes to show: of the newest release, or of all since the user's own.
  String notesFor(TrackedRepo r) {
    final skipped = skippedReleases(r);
    if (skipped.isEmpty) return r.latest?.notes ?? '';
    return [
      for (final x in skipped)
        if (cleanNotes(x.notes).isNotEmpty) '## ${x.tag}\n\n${cleanNotes(x.notes)}',
    ].join('\n\n---\n\n');
  }

  /// Adds repositories with the file that fits this device. Those that are on
  /// the list stay as they are. [keepAll] is for a backup: everything in it is
  /// added, even when GitHub cannot be asked right now.
  Future<AddReport> addMany(List<TrackedRepo> wanted, {bool keepAll = false, void Function(int done)? onProgress}) async {
    final report = AddReport();
    final gh = service.api;
    final fresh = [
      for (final r in wanted)
        if (find(r.id) == null) r,
    ];
    for (final (i, r) in fresh.indexed) {
      onProgress?.call(i);
      if (report.error == null && !r.archived) {
        try {
          try {
            r.latest = await gh.latestRelease(r.owner, r.name, includePrerelease: r.includePrerelease);
          } on GitHubException catch (e) {
            if (e.kind != ErrorKind.noReleases || r.includePrerelease) rethrow;
            r.latest = await gh.latestRelease(r.owner, r.name, includePrerelease: true);
            r.includePrerelease = true;
          }
          r.lastChecked = DateTime.now();
          if (r.chosenAsset == null) {
            r
              ..chosenAsset = bestAsset(r.latest!)?.name
              ..chosenTag = r.latest!.tag;
          }
          final asset = currentAsset(r);
          if (asset != null) r.notifiedKey = versionKey(r.latest!, asset);
        } on GitHubException catch (e) {
          if (const {ErrorKind.rateLimited, ErrorKind.offline, ErrorKind.badToken}.contains(e.kind)) {
            report.error = e;
          } else if (!keepAll) {
            report.withoutReleases.add(r.name);
            continue;
          } else {
            r.error = e.kind.name;
          }
        }
      }
      if (report.error != null && !keepAll) {
        report.left = fresh.length - i;
        break;
      }
      service.store.edit((d) {
        if (d.find(r.id) == null) d.repos.add(r);
      });
      report.added++;
      _reload();
    }
    _startAutoDownloads();
    return report;
  }

  String exportBackup() => encodeBackup(repos, categories);

  /// Throws [FormatException] when the text is not a list saved by the app.
  Future<AddReport> importBackup(String text) {
    final saved = decodeBackup(text);
    service.store.edit((d) => d.categories.addAll(saved.categories.where((c) => !d.categories.contains(c)).toList()));
    return addMany([
      for (final r in saved.repos)
        // A file for another system is chosen again for this one.
        r..chosenAsset = r.chosenAsset != null && suitability(r.chosenAsset!, deviceOs, deviceArch) > 0 ? r.chosenAsset : null,
    ], keepAll: true);
  }

  Future<void> setIncludePrerelease(String id, bool on) async {
    _editRepo(id, (r) => r.includePrerelease = on);
    await refreshOne(id);
  }

  Future<void> refreshOne(String id) async {
    try {
      await service.checkOne(id);
    } on GitHubException {
      // Stored on the repository and shown there.
    }
    _reload();
  }

  /// A computer has no translator of its own, so there it takes a Gemini key.
  bool get canTranslate => settings.geminiKey.isNotEmpty || Platform.isAndroid;

  /// The Hebrew notes of the current release, when they were already made.
  String? translationOf(TrackedRepo r) {
    // With a key, the phone's own simpler translation is made again.
    if (r.translatedText == null || (settings.geminiKey.isNotEmpty && r.translatedBy != 'gemini')) return null;
    return r.translatedFrom == notesFingerprint(notesFor(r)) ? r.translatedText : null;
  }

  Future<void> translate(String id) async {
    final repo = find(id);
    if (repo?.latest == null || !canTranslate || !translating.add(id)) return;
    translateErrors.remove(id);
    notifyListeners();
    final key = settings.geminiKey, notes = notesFor(repo!);
    try {
      final source = cleanNotes(notes);
      final text = key.isNotEmpty
          ? await GeminiTranslator(service.client, key).translate(source)
          : await translateMarkdown(source, translateOnDevice, project: repo.name);
      service.store.editRepo(id, (r) {
        r
          ..translatedFrom = notesFingerprint(notes)
          ..translatedText = text
          ..translatedBy = key.isNotEmpty ? 'gemini' : 'device';
      });
    } on TranslateException catch (e) {
      translateErrors[id] = e.kind;
    } finally {
      translating.remove(id);
      _reload();
    }
  }

  void changeSettings(void Function(AppSettings s) change) {
    service.store.edit((d) => change(d.settings));
    _reload();
    _applySchedule();
  }

  Future<bool> setAutoStart(bool on) async {
    final ok = await desktop.setAutoStart(on);
    if (ok) changeSettings((s) => s.autoStart = on);
    return ok;
  }
}

Future<AppController> createController(Notifier notifier) async {
  final folders = await appFolders();
  final store = Store(folders.state);
  if (store.modified == null) {
    // Phones are short on space, so there the previous file goes by default.
    store.edit((d) => d.settings.deleteOld = Platform.isAndroid);
  }
  return AppController(
    UpdateService(store: store, client: http.Client(), downloadRoot: folders.downloads),
    notifier,
  );
}
