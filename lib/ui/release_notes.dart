import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:intl/intl.dart' as intl;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Release notes are often written with bits of HTML that Markdown would show
/// as raw tags.
String cleanNotes(String notes) => notes
    .replaceAll('\r\n', '\n')
    .replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '')
    .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
    .replaceAllMapped(
      RegExp(r'<summary>(.*?)</summary>', caseSensitive: false, dotAll: true),
      (m) => '\n**${m[1]!.trim()}**\n\n',
    )
    .replaceAll(
      RegExp(
        r'</?(?:details|p|div|span|img|picture|source|center|sub|sup|kbd|table|thead|tbody|tr|td|th|h[1-6]|b|i|strong|em|a|ul|ol|li|video)(?:\s[^>]*)?/?>',
        caseSensitive: false,
      ),
      '',
    )
    .trim();

class ReleaseNotes extends StatelessWidget {
  const ReleaseNotes({super.key, required this.notes, required this.repoUrl});
  final String notes;
  final String repoUrl;

  @override
  Widget build(BuildContext context) {
    final text = cleanNotes(notes);
    final c = Theme.of(context).colorScheme;
    // Notes keep the direction they were written in, whatever the app language.
    final rtl = intl.Bidi.detectRtlDirectionality(text);
    final body = TextStyle(fontFamily: 'Rubik', fontSize: 15, height: 1.6, color: c.onSurface);
    TextStyle heading(double size) => body.copyWith(fontSize: size, fontWeight: FontWeight.w600, height: 1.4);
    final code = TextStyle(fontFamily: 'monospace', fontSize: 13.5, color: c.onSurface, backgroundColor: c.surfaceContainerHighest);
    final box = BoxDecoration(color: c.surfaceContainerHighest, borderRadius: BorderRadius.circular(8));
    return Directionality(
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
      child: MarkdownBody(
        data: text,
        onTapLink: (_, href, _) {
          if (href == null) return;
          final uri = Uri.parse('$repoUrl/').resolve(href);
          if (uri.isScheme('https') || uri.isScheme('http')) {
            launchUrl(uri, mode: LaunchMode.externalApplication);
          }
        },
        imageBuilder: (uri, _, alt) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: uri.isScheme('https')
              ? Image.network(
                  uri.toString(),
                  errorBuilder: (_, _, _) => Text(alt ?? '', style: body),
                )
              : Text(alt ?? '', style: body),
        ),
        styleSheet: MarkdownStyleSheet(
          a: body.copyWith(color: c.primary, decoration: TextDecoration.underline),
          p: body,
          code: code,
          h1: heading(21),
          h2: heading(19),
          h3: heading(17),
          h4: heading(16),
          h5: heading(15),
          h6: heading(15),
          em: const TextStyle(fontStyle: FontStyle.italic),
          strong: const TextStyle(fontWeight: FontWeight.w600),
          del: const TextStyle(decoration: TextDecoration.lineThrough),
          listBullet: body,
          checkbox: body.copyWith(color: c.primary),
          tableHead: body.copyWith(fontWeight: FontWeight.w600),
          tableBody: body,
          tableBorder: TableBorder.all(color: c.outlineVariant),
          tableCellsPadding: const EdgeInsets.all(8),
          blockquote: body,
          blockquotePadding: const EdgeInsets.all(12),
          blockquoteDecoration: box,
          codeblockPadding: const EdgeInsets.all(12),
          codeblockDecoration: box,
          blockSpacing: 10,
          listIndent: 24,
          horizontalRuleDecoration: BoxDecoration(border: Border(top: BorderSide(color: c.outlineVariant))),
        ),
      ),
    );
  }
}
