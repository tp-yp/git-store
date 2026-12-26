import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart' as intl;
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_controller.dart';
import '../platform/device.dart';
import 'starred_screen.dart';
import 'strings.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final _token = TextEditingController(text: widget.controller.settings.token);
  late final _gemini = TextEditingController(text: widget.controller.settings.geminiKey);
  bool _loading = false;
  final _version = PackageInfo.fromPlatform();

  @override
  void dispose() {
    _token.dispose();
    _gemini.dispose();
    super.dispose();
  }

  void _say(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _saveBackup() async {
    final s = S.of(context);
    try {
      final saved = await FilePicker.saveFile(
        fileName: 'gitstore-list.json',
        bytes: utf8.encode(widget.controller.exportBackup()),
        mimeType: 'application/json',
      );
      if (saved != null) _say(s.backupSaved);
    } catch (_) {
      _say(s.backupSaveFailed);
    }
  }

  Future<void> _loadBackup() async {
    final s = S.of(context);
    final file = await FilePicker.pickFile();
    if (file == null || !mounted) return;
    setState(() => _loading = true);
    try {
      final report = await widget.controller.importBackup(utf8.decode(await file.readAsBytes()));
      if (mounted) await showAddReport(context, s, report);
    } on FormatException {
      _say(s.backupBad);
    } catch (_) {
      _say(s.openFailed);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _saveKeys() {
    final token = _token.text.trim(), gemini = _gemini.text.trim();
    final now = widget.controller.settings;
    if (token != now.token || gemini != now.geminiKey) {
      widget.controller.changeSettings(
        (x) => x
          ..token = token
          ..geminiKey = gemini,
      );
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final s = S.of(context);
      final ctl = widget.controller;
      final set = ctl.settings;
      final muted = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.45);
      Widget row(String label, Widget control) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 16,
          runSpacing: 8,
          children: [Text(label, style: const TextStyle(fontSize: 16)), control],
        ),
      );
      Widget toggle(String title, String? sub, bool value, ValueChanged<bool> onChanged) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        subtitle: sub == null ? null : Text(sub),
        value: value,
        onChanged: onChanged,
      );
      Widget secret(String label, TextEditingController text, VoidCallback save) => Focus(
        onFocusChange: (focused) {
          if (!focused) save();
        },
        child: TextField(
          controller: text,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(
            labelText: label,
            suffixIcon: IconButton(
              tooltip: s.save,
              icon: const Icon(Icons.check),
              onPressed: () {
                save();
                FocusScope.of(context).unfocus();
              },
            ),
          ),
          onSubmitted: (_) => save(),
        ),
      );
      return Scaffold(
        appBar: AppBar(title: Text(s.settings)),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  row(
                    s.language,
                    SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: 'he', label: Text('עברית')),
                        ButtonSegment(value: 'en', label: Text('English')),
                      ],
                      selected: {set.language},
                      onSelectionChanged: (v) => ctl.changeSettings((x) => x.language = v.first),
                    ),
                  ),
                  row(
                    s.theme,
                    SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment(value: 'system', label: Text(s.themeSystem)),
                        ButtonSegment(value: 'light', label: Text(s.themeLight)),
                        ButtonSegment(value: 'dark', label: Text(s.themeDark)),
                      ],
                      selected: {set.theme},
                      onSelectionChanged: (v) => ctl.changeSettings((x) => x.theme = v.first),
                    ),
                  ),
                  row(
                    s.interval,
                    DropdownButton<int>(
                      value: set.checkHours,
                      items: [
                        for (final h in const [1, 3, 6, 12, 24]) DropdownMenuItem(value: h, child: Text(s.hours(h))),
                      ],
                      onChanged: (v) => ctl.changeSettings((x) => x.checkHours = v!),
                    ),
                  ),
                  toggle(
                    s.background,
                    isDesktop ? s.backgroundDesktop : s.backgroundAndroid,
                    set.background,
                    (v) => ctl.changeSettings((x) => x.background = v),
                  ),
                  if (!isDesktop && set.background) ...[
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(s.battery),
                      subtitle: Text(ctl.batteryUnrestricted ?? false ? s.batteryOn : s.batteryOff),
                      trailing: ctl.batteryUnrestricted ?? false
                          ? const Icon(Icons.check_circle_outline)
                          : FilledButton.tonal(onPressed: askBatteryUnrestricted, child: Text(s.allow)),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(s.lastBackground),
                      subtitle: Text(
                        set.lastBackground == null
                            ? s.never
                            : intl.DateFormat('d.M.yyyy, HH:mm').format(set.lastBackground!),
                      ),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(s.appSettings),
                      subtitle: Text(s.appSettingsSub),
                      onTap: openAppSettings,
                    ),
                  ],
                  if (isDesktop) toggle(s.autoStart, null, set.autoStart, ctl.setAutoStart),
                  if (!isDesktop)
                    toggle(s.wifiOnly, null, set.wifiOnly, (v) => ctl.changeSettings((x) => x.wifiOnly = v)),
                  toggle(s.deleteOld, null, set.deleteOld, (v) => ctl.changeSettings((x) => x.deleteOld = v)),
                  const Divider(height: 36),
                  secret(s.token, _token, _saveKeys),
                  const SizedBox(height: 8),
                  Text(s.tokenHelp, style: muted),
                  if (s.he) ...[
                    const Divider(height: 36),
                    Text(s.translation, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(s.autoTranslate),
                      subtitle: Text(ctl.canTranslate ? s.autoTranslateSub : s.autoTranslateNeedsKey),
                      value: set.autoTranslate && ctl.canTranslate,
                      onChanged: ctl.canTranslate ? (v) => ctl.changeSettings((x) => x.autoTranslate = v) : null,
                    ),
                    const SizedBox(height: 8),
                    secret(s.geminiKey, _gemini, _saveKeys),
                    const SizedBox(height: 8),
                    Text(s.geminiHelp(!isDesktop), style: muted),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        onPressed: () => launchUrl(
                          Uri.parse('https://aistudio.google.com/apikey'),
                          mode: LaunchMode.externalApplication,
                        ),
                        child: Text(s.getKey),
                      ),
                    ),
                  ],
                  const Divider(height: 36),
                  Text(s.backup, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  Text(s.backupHelp, style: muted),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonal(
                        onPressed: ctl.repos.isEmpty || _loading ? null : _saveBackup,
                        child: Text(s.backupSave),
                      ),
                      FilledButton.tonal(
                        onPressed: _loading ? null : _loadBackup,
                        child: _loading
                            ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
                            : Text(s.backupLoad),
                      ),
                    ],
                  ),
                  const SizedBox(height: 28),
                  FutureBuilder(
                    future: _version,
                    builder: (_, v) => Text(v.hasData ? 'GitStore  ·  ${s.version(v.data!.version)}' : '', style: muted),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
