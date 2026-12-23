import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:workmanager/workmanager.dart';

import '../core/github_api.dart';
import '../core/models.dart';
import '../core/store.dart';
import '../core/update_service.dart';
import '../ui/strings.dart';
import 'device.dart';
import 'notifier.dart';

const _checkTask = 'check';
const _downloadTask = 'download';

/// Android runs this in its own isolate, with the app closed or open.
@pragma('vm:entry-point')
void backgroundMain() {
  Workmanager().executeTask((task, _) async {
    WidgetsFlutterBinding.ensureInitialized();
    final folders = await appFolders();
    final client = http.Client();
    try {
      final service = UpdateService(
        store: Store(folders.state),
        client: client,
        downloadRoot: folders.downloads,
      );
      final settings = service.store.read().settings;
      final notifier = Notifier();
      await notifier.init();
      final s = S(settings.language == 'he');
      if (task == _downloadTask) return await _downloadPending(service, notifier, s);
      service.store.edit((d) => d.settings.lastBackground = DateTime.now());
      final result = await service.checkAll();
      for (final r in result.fresh) {
        await notifier.newRelease(r, s, downloaded: false);
      }
      if (service.pendingAutoDownloads().isNotEmpty) await scheduleAutoDownload(settings);
      return true;
    } finally {
      client.close();
    }
  });
}

Future<bool> _downloadPending(UpdateService service, Notifier notifier, S s) async {
  var ok = true;
  for (final repo in service.pendingAutoDownloads()) {
    if (service.isBusyElsewhere(repo)) continue;
    try {
      await service.download(repo.id);
      final done = service.store.read().find(repo.id);
      if (done != null) await notifier.newRelease(done, s, downloaded: true);
    } on GitHubException catch (e) {
      // Only a lost connection is worth an automatic retry by the system.
      if (e.kind == ErrorKind.offline) ok = false;
    }
  }
  return ok;
}

/// Brings the system's schedule in line with the settings.
Future<void> syncSchedule(AppSettings settings) async {
  if (!Platform.isAndroid) return;
  if (!settings.background) {
    await Workmanager().cancelByUniqueName(_checkTask);
    return;
  }
  await Workmanager().registerPeriodicTask(
    _checkTask,
    _checkTask,
    frequency: Duration(hours: settings.checkHours),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
    constraints: Constraints(networkType: NetworkType.connected),
  );
}

Future<void> scheduleAutoDownload(AppSettings settings) => Workmanager().registerOneOffTask(
  _downloadTask,
  _downloadTask,
  existingWorkPolicy: ExistingWorkPolicy.replace,
  constraints: Constraints(
    networkType: settings.wifiOnly ? NetworkType.unmetered : NetworkType.connected,
  ),
);
