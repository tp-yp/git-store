import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:workmanager/workmanager.dart';

import 'app_controller.dart';
import 'platform/background.dart';
import 'platform/desktop.dart';
import 'platform/device.dart';
import 'platform/notifier.dart';
import 'ui/home_screen.dart';
import 'ui/theme.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  DesktopShell? shell;
  if (isDesktop && !await claimSingleInstance(() => shell?.show())) {
    // The copy that is already running shows its window instead.
    await exitApp();
    return;
  }
  if (!isDesktop) await Workmanager().initialize(backgroundMain);

  final opened = ValueNotifier<String?>(null);
  final notifier = Notifier();
  await notifier.init(
    onTap: (id) {
      opened.value = id;
      shell?.show();
    },
  );
  final controller = await createController(notifier);
  opened.value = await notifier.launchedFrom();

  if (isDesktop) {
    final s = shell = DesktopShell(
      keepRunning: () => controller.settings.background,
      onCheck: () => controller.checkAll(announce: true),
    );
    await s.init(hidden: args.contains('--hidden'), strings: controller.strings);
    var language = controller.settings.language;
    controller.addListener(() {
      if (controller.settings.language == language) return;
      language = controller.settings.language;
      unawaited(s.setStrings(controller.strings));
    });
  }
  runApp(GitStoreApp(controller: controller, opened: opened));
  unawaited(controller.start());
}

class GitStoreApp extends StatefulWidget {
  const GitStoreApp({super.key, required this.controller, required this.opened});

  final AppController controller;

  /// Set to a repository id when a notification about it is tapped.
  final ValueNotifier<String?> opened;

  @override
  State<GitStoreApp> createState() => _GitStoreAppState();
}

class _GitStoreAppState extends State<GitStoreApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(widget.controller.resumed()));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final settings = widget.controller.settings;
      return MaterialApp(
        title: 'GitStore',
        debugShowCheckedModeBanner: false,
        locale: Locale(settings.language),
        supportedLocales: const [Locale('he'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        themeMode: switch (settings.theme) {
          'light' => ThemeMode.light,
          'dark' => ThemeMode.dark,
          _ => ThemeMode.system,
        },
        home: HomeScreen(controller: widget.controller, opened: widget.opened),
      );
    },
  );
}
