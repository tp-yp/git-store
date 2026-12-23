// The listener-based API is what fits here. Both packages mark it deprecated in
// favour of their native one, so move over before upgrading them.
// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter/widgets.dart' show Size;
import 'package:path/path.dart' as p;
import 'package:tray_manager/legacy.dart';
import 'package:window_manager/legacy.dart';

import '../ui/strings.dart';

const _port = 47653;
const _hello = 'gitstore:show';

/// Lets one copy run at a time. Returns false when another copy is already
/// running; that copy has then been asked to show its window.
Future<bool> claimSingleInstance(void Function() onShow) async {
  // Test runs with their own folder are separate copies on purpose.
  if (Platform.environment['GITSTORE_HOME'] != null) return true;
  try {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, _port);
    server.listen((c) {
      utf8.decoder.bind(c).transform(const LineSplitter()).listen(
        (line) {
          if (line != _hello) return;
          c.writeln('ok');
          onShow();
          c.flush().whenComplete(c.destroy);
        },
        onError: (_) => c.destroy(),
      );
    });
    return true;
  } on SocketException {
    try {
      final c = await Socket.connect(InternetAddress.loopbackIPv4, _port, timeout: const Duration(seconds: 2));
      c.writeln(_hello);
      final answer = await utf8.decoder.bind(c).transform(const LineSplitter()).first.timeout(const Duration(seconds: 2));
      c.destroy();
      return answer != 'ok';
    } catch (_) {
      return true; // Some other program owns the port.
    }
  }
}

class DesktopShell with TrayListener, WindowListener {
  DesktopShell({required this.keepRunning, required this.onCheck});

  final bool Function() keepRunning;
  final void Function() onCheck;
  bool _tray = false;

  Future<void> init({required bool hidden, required S strings}) async {
    await windowManager.ensureInitialized();
    windowManager.addListener(this);
    await windowManager.setPreventClose(true);
    await windowManager.waitUntilReadyToShow(
      const WindowOptions(size: Size(1080, 740), minimumSize: Size(420, 520), center: true, title: 'GitStore'),
    );
    try {
      if (Platform.isLinux && !await _linuxHasTray()) throw StateError('no tray');
      await trayManager.setIcon('assets/icon.png');
      trayManager.addListener(this);
      _tray = true;
      await setStrings(strings);
    } catch (e) {
      stderr.writeln('No tray icon: $e');
      _tray = false;
    }
    // Without a tray icon a hidden window could not be brought back.
    if (!hidden || !_tray) await show();
  }

  /// Some desktops, such as plain GNOME, have no tray. Hiding the window there
  /// would leave no way back to it, so closing must quit instead.
  static Future<bool> _linuxHasTray() async {
    final bus = DBusClient.session();
    try {
      return await bus.nameHasOwner('org.kde.StatusNotifierWatcher');
    } finally {
      await bus.close();
    }
  }

  Future<void> setStrings(S s) async {
    if (!_tray) return;
    await trayManager.setContextMenu(
      Menu(items: [
        MenuItem(key: 'open', label: s.trayOpen),
        MenuItem(key: 'check', label: s.checkNow),
        MenuItem.separator(),
        MenuItem(key: 'quit', label: s.trayQuit),
      ]),
    );
    try {
      await trayManager.setToolTip('GitStore');
    } catch (_) {
      // Not supported by every Linux panel.
    }
  }

  Future<void> show() async {
    await windowManager.show();
    await windowManager.focus();
  }

  Future<void> quit() async {
    if (_tray) await trayManager.destroy();
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
    exit(0);
  }

  @override
  void onWindowClose() {
    if (_tray && keepRunning()) {
      unawaited(windowManager.hide());
    } else {
      unawaited(quit());
    }
  }

  @override
  void onTrayIconMouseDown() => unawaited(show());

  @override
  void onTrayIconRightMouseDown() {
    if (!Platform.isLinux) unawaited(trayManager.popUpContextMenu());
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'open':
        unawaited(show());
      case 'check':
        onCheck();
      case 'quit':
        unawaited(quit());
    }
  }
}

/// Leaves without having shown a window.
Future<void> exitApp() async => exit(0);

/// Registers the app to start, hidden, when the user signs in.
Future<bool> setAutoStart(bool on) async {
  final exe = Platform.resolvedExecutable;
  if (Platform.isWindows) {
    const key = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
    final r = await Process.run('reg', [
      ...on ? ['add', key, '/v', 'GitStore', '/t', 'REG_SZ', '/d', '"$exe" --hidden'] : ['delete', key, '/v', 'GitStore'],
      '/f',
    ]);
    return r.exitCode == 0 || !on;
  }
  if (Platform.isLinux) {
    final env = Platform.environment;
    final config = env['XDG_CONFIG_HOME'] ?? p.join(env['HOME'] ?? '.', '.config');
    final f = File(p.join(config, 'autostart', 'gitstore.desktop'));
    try {
      if (on) {
        f.parent.createSync(recursive: true);
        f.writeAsStringSync('[Desktop Entry]\nType=Application\nName=GitStore\nExec="$exe" --hidden\n');
      } else if (f.existsSync()) {
        f.deleteSync();
      }
      return true;
    } on FileSystemException {
      return false;
    }
  }
  return false;
}
