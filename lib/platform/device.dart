import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/asset_matcher.dart';
import '../core/translator.dart';

final bool isDesktop = Platform.isWindows || Platform.isLinux || Platform.isMacOS;

TargetOs get deviceOs => Platform.isWindows
    ? TargetOs.windows
    : Platform.isAndroid
    ? TargetOs.android
    : Platform.isMacOS
    ? TargetOs.macos
    : TargetOs.linux;

String get deviceArch {
  final abi = Abi.current().toString();
  if (abi.endsWith('arm64')) return 'arm64';
  if (abi.endsWith('arm')) return 'armv7';
  if (abi.endsWith('ia32')) return 'x86';
  return 'x64';
}

/// Where the app keeps its state and puts downloads.
Future<({Directory state, Directory downloads})> appFolders() async {
  final override = Platform.environment['GITSTORE_HOME'];
  if (isDesktop && override != null && override.isNotEmpty) {
    return (state: Directory(override), downloads: Directory(p.join(override, 'downloads')));
  }
  final state = await getApplicationSupportDirectory();
  if (Platform.isAndroid) {
    final ext = await getExternalStorageDirectory() ?? state;
    return (state: state, downloads: Directory(p.join(ext.path, 'downloads')));
  }
  final d = await getDownloadsDirectory() ?? state;
  return (state: state, downloads: Directory(p.join(d.path, 'GitStore')));
}

enum OpenResult { opened, needsPermission, failed }

const _channel = MethodChannel('git_store/device');

/// Hands a downloaded file to the system: the package installer for an APK,
/// the setup program itself on a computer.
Future<OpenResult> openDownloaded(String path) async {
  try {
    if (Platform.isAndroid) {
      final r = await _channel.invokeMethod<String>('open', {'path': path});
      return switch (r) {
        'opened' => OpenResult.opened,
        'permission' => OpenResult.needsPermission,
        _ => OpenResult.failed,
      };
    }
    if (Platform.isLinux && extensionOf(path) == '.appimage') {
      final chmod = await Process.run('chmod', ['u+x', path]);
      if (chmod.exitCode != 0) return OpenResult.failed;
      await Process.start(path, const [], mode: ProcessStartMode.detached);
      return OpenResult.opened;
    }
    return await launchUrl(Uri.file(path)) ? OpenResult.opened : OpenResult.failed;
  } on PlatformException {
    return OpenResult.failed;
  } on ProcessException {
    return OpenResult.failed;
  }
}

Future<void> revealInFolder(String path) async {
  if (Platform.isWindows) {
    await Process.start('explorer.exe', ['/select,', path], mode: ProcessStartMode.detached);
  } else {
    await launchUrl(Uri.directory(p.dirname(path)));
  }
}

/// Android only. English sentences to Hebrew, on the phone itself. The first use
/// downloads the language files.
Future<List<String>> translateOnDevice(List<String> texts) async {
  try {
    return await _channel.invokeListMethod<String>('translate', {'texts': texts}) ?? const [];
  } on PlatformException catch (e) {
    throw TranslateException(e.code == 'model' ? TranslateError.offline : TranslateError.failed);
  }
}

/// Android only. Package and version inside an APK file.
Future<({String package, int version})?> readApk(String path) async {
  if (!Platform.isAndroid || extensionOf(path) != '.apk') return null;
  try {
    final m = await _channel.invokeMapMethod<String, dynamic>('apkInfo', {'path': path});
    return m == null ? null : (package: m['package'] as String, version: m['version'] as int);
  } on PlatformException {
    return null;
  }
}

/// Android only. The version installed now, or null when it is not installed.
Future<int?> installedVersionOf(String package) =>
    _channel.invokeMethod<int>('installedVersion', {'package': package});

/// Android only. Whether the system lets the app work without battery limits.
/// Without that it may put off the background check for a day or more.
Future<bool> isBatteryUnrestricted() async =>
    await _channel.invokeMethod<bool>('batteryUnrestricted') ?? false;

/// Android only. Shows the system's own question about it.
Future<void> askBatteryUnrestricted() => _channel.invokeMethod<void>('askBatteryUnrestricted');

/// Android only. The system's page about this app. Some makers keep a separate
/// "auto start" switch there, or near it.
Future<void> openAppSettings() => _channel.invokeMethod<void>('appSettings');
