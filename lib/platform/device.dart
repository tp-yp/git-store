import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:apk_installer/apk_installer.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/asset_matcher.dart';
import '../core/models.dart';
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

/// The file most likely meant for this device, when there is a good one.
ReleaseAsset? bestAsset(Release release) {
  final best = sortForDevice(release.assets, deviceOs, deviceArch).firstOrNull;
  return best != null && suitability(best.name, deviceOs, deviceArch) > 0 ? best : null;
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

enum OpenResult {
  opened,

  /// Android reports how it ended. A computer only knows that it opened.
  installed,
  needsPermission,

  /// Android does not install an older version over a newer one.
  olderThanInstalled,
  conflict,
  cancelled,
  failed,
}

const _channel = MethodChannel('git_store/device');

/// Hands a downloaded file to the system: the package installer for an APK,
/// the setup program itself on a computer.
Future<OpenResult> openDownloaded(String path) async {
  try {
    if (Platform.isAndroid) {
      if (extensionOf(path) == '.apk') {
        return switch (await installApk(path)) {
          InstallResult.installed => OpenResult.installed,
          InstallResult.permission => OpenResult.needsPermission,
          InstallResult.conflict => OpenResult.conflict,
          InstallResult.cancelled => OpenResult.cancelled,
          InstallResult.user || InstallResult.failed => OpenResult.failed,
        };
      }
      final r = await _channel.invokeMethod<String>('open', {'path': path});
      return r == 'opened' ? OpenResult.opened : OpenResult.failed;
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

/// Android only. Whether the system lets the app work without battery limits.
/// Without that it may put off the background check for a day or more.
Future<bool> isBatteryUnrestricted() async =>
    await _channel.invokeMethod<bool>('batteryUnrestricted') ?? false;

/// Android only. Shows the system's own question about it.
Future<void> askBatteryUnrestricted() => _channel.invokeMethod<void>('askBatteryUnrestricted');

/// Android only. The system's page about this app. Some makers keep a separate
/// "auto start" switch there, or near it.
Future<void> openAppSettings() => _channel.invokeMethod<void>('appSettings');
