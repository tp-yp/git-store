import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_controller.dart';
import '../core/models.dart';
import '../core/translator.dart';
import '../core/update_service.dart';
import 'release_notes.dart';
import 'strings.dart';
import 'widgets.dart';

/// The release notes, in the original or in Hebrew.
class NotesSection extends StatefulWidget {
  const NotesSection({super.key, required this.controller, required this.repo});
  final AppController controller;
  final TrackedRepo repo;

  @override
  State<NotesSection> createState() => _NotesSectionState();
}

class _NotesSectionState extends State<NotesSection> {
  bool _original = false;

  /// What was already sent for translation without being asked, so that an
  /// error does not repeat itself on every rebuild.
  String? _tried;

  AppController get _ctl => widget.controller;
  String get _notes => _ctl.notesFor(widget.repo);
  bool get _offered => _ctl.strings.he && needsTranslation(_notes);

  @override
  void initState() {
    super.initState();
    _auto();
  }

  @override
  void didUpdateWidget(NotesSection old) {
    super.didUpdateWidget(old);
    _auto();
  }

  void _auto() {
    if (_ctl.wantsHistory(widget.repo)) {
      // Translating waits for it, so that it is done once and for everything.
      scheduleMicrotask(() => _ctl.loadHistory(widget.repo.id));
      return;
    }
    if (!_ctl.settings.autoTranslate || !_ctl.canTranslate || !_offered) return;
    final key = '${widget.repo.id} ${notesFingerprint(_notes)}';
    if (_tried == key || _ctl.translationOf(widget.repo) != null) return;
    _tried = key;
    _original = false;
    scheduleMicrotask(() => _ctl.translate(widget.repo.id));
  }

  void _translate() {
    if (_ctl.canTranslate) {
      setState(() => _original = false);
      _ctl.translate(widget.repo.id);
    } else {
      _openGoogle();
    }
  }

  Future<void> _openGoogle() async {
    final text = cleanNotes(_notes);
    var uri = Uri.https('translate.google.com', '/', {'sl': 'en', 'tl': 'iw', 'op': 'translate', 'text': text});
    // Windows does not open addresses longer than about 2,000 characters.
    if (uri.toString().length > 2000) {
      final messenger = ScaffoldMessenger.of(context);
      final message = S.of(context).pasteInGoogle;
      await Clipboard.setData(ClipboardData(text: text));
      messenger.showSnackBar(SnackBar(content: Text(message)));
      uri = Uri.https('translate.google.com', '/', {'sl': 'en', 'tl': 'iw', 'op': 'translate'});
    }
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final muted = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.4);
    final release = widget.repo.latest!;
    final skipped = _ctl.skippedReleases(widget.repo);
    final notes = _notes;
    final translated = _offered ? _ctl.translationOf(widget.repo) : null;
    final showing = translated != null && !_original;
    final busy = _ctl.translating.contains(widget.repo.id);
    final error = _ctl.translateErrors[widget.repo.id];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 16,
          children: [
            Text(
              skipped.isEmpty ? s.notes : s.changedSince(currentTag(widget.repo)!, skipped.length),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            if (busy)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 10),
                  Text(s.translating, style: muted),
                ],
              )
            else if (translated != null)
              TextButton(
                onPressed: () => setState(() => _original = !_original),
                child: Text(showing ? s.showOriginal : s.showTranslation),
              )
            else if (_offered)
              TextButton.icon(
                onPressed: _translate,
                icon: const Icon(Icons.translate, size: 18),
                label: Text(_ctl.canTranslate ? s.translate : s.translateInGoogle),
              ),
          ],
        ),
        if (skipped.isEmpty && release.title != release.tag) ...[const SizedBox(height: 4), Ltr(release.title, maxLines: 3, style: muted)],
        const SizedBox(height: 12),
        if (error != null && !busy && translated == null) ...[
          ErrorNote(s.translateError(error), onRetry: _translate),
          const SizedBox(height: 12),
        ],
        if (cleanNotes(notes).isEmpty)
          Text(s.noNotes, style: muted)
        else
          ReleaseNotes(
            notes: showing ? translated : notes,
            repoUrl: widget.repo.url,
            rtl: showing ? true : null,
          ),
        if (showing) ...[
          const SizedBox(height: 14),
          Text(s.translatedBy(widget.repo.translatedBy == 'gemini'), style: muted.copyWith(fontSize: 12.5)),
        ],
      ],
    );
  }
}
