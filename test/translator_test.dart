import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:git_store/core/translator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const notes = '''
## What's new

- Faster start on **Windows** in `config.json`, see [the full guide](https://a.b/c) by @dana (#142)
  * [ ] Bump cli from 1.2.3 to v2.0.0-rc.1
**Full Changelog**: https://github.com/a/b/compare/v1...v2

| Platform | File |
|---|---|
| Windows | setup.exe |

```sh
run the thing
```
> Nested quote''';

void main() {
  test('only the words change', () async {
    final seen = <String>[];
    final out = await translateMarkdown(notes, (t) async {
      seen.addAll(t);
      return [for (final x in t) x.toUpperCase()];
    });
    expect(out, '''
## WHAT'S NEW

- FASTER START ON Windows IN `config.json`, SEE [THE FULL GUIDE](https://a.b/c) BY @dana (#142)
  * [ ] BUMP CLI FROM 1.2.3 TO v2.0.0-rc.1
FULL CHANGELOG: https://github.com/a/b/compare/v1...v2

| PLATFORM | FILE |
|---|---|
| WINDOWS | setup.exe |

```sh
run the thing
```
> NESTED QUOTE''');
    expect(seen, everyElement(isNot(contains('http'))));
  });

  test('names stay as they are', () async {
    Future<String> tr(String t) => translateMarkdown(t, (x) async => [for (final s in x) s.toUpperCase()], project: 'markor');
    expect(await tr('Update Mermaid from 11.6.0 to 11.17.2, thanks to Dana'), 'UPDATE Mermaid FROM 11.6.0 TO 11.17.2, THANKS TO Dana');
    expect(await tr('Markor: markor:// deep link scheme'), 'Markor: markor:// DEEP LINK SCHEME');
    expect(await tr('ViewMode: Fix the search'), 'ViewMode: FIX THE SEARCH');
    expect(await tr('Bug Fixes'), 'BUG FIXES');
  });

  test('a lost or misplaced placeholder does not lose or break anything', () async {
    for (final damage in <String Function(String)>[
      (s) => s.replaceAll(RegExp(r'\{\d+\}'), ''),
      (s) => s.replaceAll('{', '{ '),
      (s) => s.replaceAll('{1}', '{9}').replaceAll('{2}', '{1}').replaceAll('{9}', '{2}'),
    ]) {
      final out = await translateMarkdown(notes, (t) async => [for (final x in t) damage(x.toUpperCase())]);
      expect(out, contains('IN `config.json`, SEE [THE FULL GUIDE](https://a.b/c) BY @dana (#142)'));
    }
  });

  test('code stays left to right', () {
    expect(isolateCode('אפשרות `--quiet`\n```\na -b\n```\nסוף'), 'אפשרות \u2066`--quiet`\u2069\n```\n\u2066a -b\u2069\n```\nסוף');
  });

  test('knows which notes to offer', () {
    expect(needsTranslation(notes), isTrue);
    expect(needsTranslation('תיקון תצוגה ב-Windows 11 וייצוא לקובץ PDF'), isFalse);
    expect(needsTranslation('https://github.com/a/b/compare/v1...v2'), isFalse);
    expect(needsTranslation(''), isFalse);
  });

  group('Gemini', () {
    http.Response json(Object o, [int status = 200]) => http.Response.bytes(utf8.encode(jsonEncode(o)), status);
    Object answer(String text, [String finish = 'STOP']) => {
      'candidates': [
        {
          'finishReason': finish,
          'content': {
            'parts': [
              {'text': 'thinking', 'thought': true},
              {'text': text},
            ],
          },
        },
      ],
    };
    Future<String> run(MockClientHandler h, [String text = 'Hi there']) =>
        GeminiTranslator(MockClient(h), 'k', baseUrl: 'https://g.test').translate(text);
    Matcher fails(TranslateError e) => throwsA(isA<TranslateException>().having((x) => x.kind, 'kind', e));

    test('sends the key in a header and returns the text', () async {
      expect(await run((r) async {
        expect(r.headers['x-goog-api-key'], 'k');
        expect(r.url.toString(), isNot(contains('key')));
        return json(answer('שלום\n'));
      }), 'שלום');
    });

    test('moves to a newer model when this one is retired', () async {
      expect(await run((r) async {
        if (r.method == 'GET') {
          return json({
            'models': [
              {'name': 'models/gemini-4-flash-lite'},
              {'name': 'models/gemini-4.5-flash-lite'},
              {'name': 'models/gemini-5-pro'},
            ],
          });
        }
        return r.url.path.contains('gemini-4.5-flash-lite') ? json(answer('שלום')) : json({}, 404);
      }), 'שלום');
    });

    test('explains failures and never stores half an answer', () {
      expect(run((_) async => json({'error': {'message': 'API key not valid.'}}, 400)), fails(TranslateError.badKey));
      expect(run((_) async => json({}, 429)), fails(TranslateError.limit));
      expect(run((_) async => json({}, 503)), fails(TranslateError.failed));
      expect(run((_) async => json(answer('חצי', 'MAX_TOKENS'))), fails(TranslateError.failed));
      expect(run((_) async => throw http.ClientException('x')), fails(TranslateError.offline));
    });

    test('very long notes continue in the original', () async {
      final long = List.filled(3000, 'some words').join('\n');
      final out = await run((_) async => json(answer('תרגום')), long);
      expect(out, startsWith('תרגום\nsome words'));
      expect(out.length, long.length - 24000 + 5 + 24000 - long.lastIndexOf('\n', 24000));
    });
  });
}
