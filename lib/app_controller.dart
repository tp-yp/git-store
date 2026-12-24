import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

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
  int received = 0;
  int total = 0;
  final cancel = CancelToken();
  double? get fraction => total > 0 ? received / total : null;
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
  final Map<String, TranslateError> translateErrors = {};

  AppSettings get settings => _data.settings;
  List<TrackedRepo> get repos => _data.repos;
  S get strings => S(settings.language == 'he');
  TrackedRepo? find(String id) => _data.find(id);

  int get updateCount => repos
      .where((r) => const {RepoStatus.updateAvailable, RepoStatus.downloaded}.contains(statusOf(r)))
      .length;

  void _reload() {
    _data = service.store.read();
    _seenModified = service.store.modified;
    notifyListeners();
  }

  Future<void> start() async {
    _reload();
    _applySchedule();
    if (Platform.isAndroid) {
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
    if (pending.isEmpty) return;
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

  Future<bool> download(String id) async {
    if (downloads.containsKey(id)) return false;
    final progress = downloads[id] = DownloadProgress();
    downloadErrors.remove(id);
    notifyListeners();
    var lastTick = DateTime.now();
    try {
      final file = await service.download(
        id,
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
    final apk = await readApk(path);
    if (apk != null) {
      service.store.editRepo(id, (r) {
        r
          ..packageName = apk.package
          ..packageVersionCode = apk.version;
      });
    }
    final result = await openDownloaded(path);
    // Android reports the truth later (syncInstalled). A computer does not
    // tell, so opening the installer counts, and the menu can undo it.
    if (result == OpenResult.opened && apk == null) {
      service.store.editRepo(id, (r) => r.installedKey = r.downloadedKey);
    }
    _reload();
    return result;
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
        } else if (installed >= wanted) {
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
    _editRepo(id, (r) => r.autoDownload = on);
    if (on) _startAutoDownloads();
  }

  void setNotify(String id, bool on) => _editRepo(id, (r) => r.notify = on);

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
    return r.translatedFrom == notesFingerprint(r.latest?.notes ?? '') ? r.translatedText : null;
  }

  Future<void> translate(String id) async {
    final notes = find(id)?.latest?.notes;
    if (notes == null || !canTranslate || !translating.add(id)) return;
    translateErrors.remove(id);
    notifyListeners();
    final key = settings.geminiKey;
    try {
      final source = cleanNotes(notes);
      final text = key.isNotEmpty
          ? await GeminiTranslator(service.client, key).translate(source)
          : await translateMarkdown(source, translateOnDevice, project: find(id)!.name);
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
