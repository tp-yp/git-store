import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../core/models.dart';
import '../ui/strings.dart';

class Notifier {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  /// A system without a notification service must not stop the app.
  Future<void> init({void Function(String repoId)? onTap}) async {
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_notification'),
          linux: LinuxInitializationSettings(defaultActionName: 'Open'),
          windows: WindowsInitializationSettings(
            appName: 'GitStore',
            appUserModelId: 'TpYp.GitStore',
            guid: '5b0a7a54-6c1f-4f0e-9d53-2f6f0f0c8e21',
          ),
        ),
        onDidReceiveNotificationResponse: (r) {
          final id = r.payload;
          if (id != null && id.isNotEmpty) onTap?.call(id);
        },
      );
      _ready = true;
    } catch (e) {
      debugPrint('Notifications are unavailable: $e');
      _ready = false;
    }
  }

  /// The repository whose notification started the app, if that is how it opened.
  Future<String?> launchedFrom() async {
    if (!_ready || !Platform.isAndroid) return null;
    final d = await _plugin.getNotificationAppLaunchDetails();
    return (d?.didNotificationLaunchApp ?? false) ? d!.notificationResponse?.payload : null;
  }

  Future<void> askPermission() async {
    if (!_ready || !Platform.isAndroid) return;
    await _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
  }

  Future<void> newRelease(TrackedRepo repo, S s, {required bool downloaded, bool installed = false}) async {
    if (!_ready || !repo.notify || repo.latest == null) return;
    try {
      await _plugin.show(
        // Same number for the same repository, so "downloaded" replaces "available".
        id: _stableId(repo.id),
        title: installed ? s.notifyUpdated(repo.name) : s.notifyTitle(repo.name),
        body: installed ? s.installedVersion(repo.latest!.tag) : s.notifyBody(repo.latest!.tag, downloaded),
        payload: repo.id,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'releases',
            s.he ? 'שחרורים חדשים' : 'New releases',
            onlyAlertOnce: true,
          ),
          linux: const LinuxNotificationDetails(),
          windows: const WindowsNotificationDetails(),
        ),
      );
    } catch (_) {
      // The release is still shown in the app.
    }
  }

  /// `String.hashCode` differs between runs, so it cannot be used here.
  static int _stableId(String id) =>
      id.codeUnits.fold(17, (h, c) => (h * 31 + c) & 0x3fffffff);
}
