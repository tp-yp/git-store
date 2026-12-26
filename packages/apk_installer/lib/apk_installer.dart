import 'package:flutter/services.dart';

const _channel = MethodChannel('apk_installer');

enum InstallResult {
  installed,

  /// The user has not allowed this app to install others.
  permission,

  /// Only when silent: the system wants a person to confirm this one.
  user,
  cancelled,

  /// The installed app is signed with another key.
  conflict,
  failed,
}

/// Package and version inside an APK file, or null when it is not one.
Future<({String package, int version})?> readApk(String path) async {
  final m = await _channel.invokeMapMethod<String, dynamic>('apkInfo', {'path': path});
  return m == null ? null : (package: m['package'] as String, version: m['version'] as int);
}

/// The version installed now, or null when it is not installed.
Future<int?> installedVersionOf(String package) =>
    _channel.invokeMethod<int>('installedVersion', {'package': package});

/// Android 12 or later. Even there only for apps that this app installed.
Future<bool> canUpdateSilently() async => await _channel.invokeMethod<bool>('canUpdateSilently') ?? false;

Future<bool> installingAllowed() async => await _channel.invokeMethod<bool>('allowed') ?? false;

Future<void> askInstallingAllowed() => _channel.invokeMethod<void>('askAllowed');

/// Shows the system's own question about removing the app.
Future<void> uninstall(String package) => _channel.invokeMethod<void>('uninstall', {'package': package});

Future<InstallResult> installApk(String path, {bool silent = false}) async {
  final r = await _channel.invokeMethod<String>('install', {'path': path, 'silent': silent});
  return InstallResult.values.asNameMap()[r] ?? InstallResult.failed;
}
