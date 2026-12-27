import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:git_store/core/asset_matcher.dart';
import 'package:git_store/core/backup.dart';
import 'package:git_store/core/downloader.dart';
import 'package:git_store/core/github_api.dart';
import 'package:git_store/core/models.dart';
import 'package:git_store/core/repo_link.dart';
import 'package:git_store/core/store.dart';
import 'package:git_store/core/update_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Release rel(String tag, List<String> names) => Release(
  tag: tag, title: tag, notes: '', publishedAt: null, prerelease: false, htmlUrl: '',
  assets: [
    for (final (i, n) in names.indexed)
      ReleaseAsset(id: i, name: n, size: 1, downloadUrl: 'https://x/$n', apiUrl: '', updatedAt: 't'),
  ],
);

String? match(String chosen, String tag, String newTag, List<String> names) =>
    matchAsset(release: rel(newTag, names), chosenAsset: chosen, chosenTag: tag)?.name;

void main() {
  group('repo link', () {
    test('accepts common forms', () {
      for (final s in [
        'https://github.com/localsend/localsend',
        'github.com/localsend/localsend/',
        'http://www.github.com/localsend/localsend/releases/tag/v1.0?x=1#y',
        'git@github.com:localsend/localsend.git',
        'https://github.com/localsend/localsend.git',
        ' localsend/localsend ',
      ]) {
        final r = parseRepoLink(s);
        expect((r?.owner, r?.name), ('localsend', 'localsend'), reason: s);
      }
    });
    test('rejects others', () {
      for (final s in ['', 'hello', 'https://gitlab.com/a/b', 'https://github.com/onlyowner', 'a/b/c', 'https://evil.com/github.com/a/b', 'a/..']) {
        expect(parseRepoLink(s), isNull, reason: s);
      }
    });
  });

  test('user link', () {
    for (final s in ['@dana-1', 'https://github.com/dana-1', 'github.com/dana-1/', 'https://github.com/orgs/dana-1', 'https://github.com/dana-1?tab=repositories']) {
      expect(parseUserLink(s), 'dana-1', reason: s);
    }
    for (final s in ['dana', 'dana/app', 'https://github.com/dana/app', 'https://gitlab.com/dana', '']) {
      expect(parseUserLink(s), isNull, reason: s);
    }
  });

  group('matching', () {
    test('follows version changes and keeps architecture', () {
      expect(match('App-1.2.0-x64.exe', 'v1.2.0', 'v1.10.0', ['App-1.10.0-x86.exe', 'App-1.10.0-arm64.exe', 'App-1.10.0-x64.exe', 'App-1.10.0-x64.exe.sha256', 'App-1.10.0-x64.msi']), 'App-1.10.0-x64.exe');
      expect(match('app-arm64-v8a-release-v2.1.apk', 'v2.1', 'v3', ['app-armeabi-v7a-release-v3.apk', 'app-arm64-v8a-release-v3.apk', 'app-x86_64-release-v3.apk']), 'app-arm64-v8a-release-v3.apk');
      expect(match('tool_1.0_linux_amd64.tar.gz', '1.0', '1.1-rc1', ['tool_1.1-rc1_linux_arm64.tar.gz', 'tool_1.1-rc1_linux_amd64.tar.gz']), 'tool_1.1-rc1_linux_amd64.tar.gz');
      expect(match('setup64.exe', 'v5', 'v6', ['setup32.exe', 'setup64.exe']), 'setup64.exe');
      expect(match('app-64.exe', 'v5', 'v6', ['app-32.exe', 'app-64.zip']), isNull);
      expect(match('My-App-1.0-win-x64.exe', 'v1.0', 'v2.0', ['MyThing.txt', 'My-App-2.0-windows-x64.exe']), 'My-App-2.0-windows-x64.exe');
      expect(match('My-App-stable-1.0-win-x64.exe', 'v1.0', 'v2.0', ['My-App-2.0-win-x64.exe']), 'My-App-2.0-win-x64.exe');
    });
    test('keeps installer and portable apart', () {
      expect(match('App-1.0-x64-portable.exe', 'v1.0', 'v1.1', ['App-1.1-x64-setup.exe', 'App-1.1-x64-portable.exe']), 'App-1.1-x64-portable.exe');
      expect(match('App-1.0-x64-portable.exe', 'v1.0', 'v1.1', ['App-1.1-x64-setup.exe']), isNull);
    });
    test('version equal to an architecture number', () {
      expect(match('app-63-x86_64.exe', 'v63', 'v64', ['app-64-x86_64.exe', 'app-64-x86.exe']), 'app-64-x86_64.exe');
    });
    test('commit hashes', () {
      expect(match('app-nightly-a1b2c3d.apk', 'nightly', 'nightly', ['app-nightly-ffe0123.apk']), 'app-nightly-ffe0123.apk');
    });
    test('never substitutes another file type or architecture', () {
      expect(match('App-1.0-x64.exe', 'v1.0', 'v1.1', ['App-1.1-arm64.exe', 'App-1.1-x64.zip']), isNull);
    });
    test('suggests the right file for the device', () {
      const names = ['a.sha256', 'app-x86_64.apk', 'app-arm64-v8a.apk', 'app-universal.apk', 'app-1.0-x64.exe', 'app-1.0-arm64.exe', 'app.dmg', 'app-x86_64.AppImage'];
      String best(TargetOs os, String arch) => sortForDevice(rel('1', names).assets, os, arch).first.name;
      expect(best(TargetOs.android, 'arm64'), 'app-arm64-v8a.apk');
      expect(best(TargetOs.windows, 'x64'), 'app-1.0-x64.exe');
      expect(best(TargetOs.linux, 'x64'), 'app-x86_64.AppImage');
    });
  });

  group('service', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('gitstore'));
    tearDown(() => dir.deleteSync(recursive: true));

    final body = utf8.encode('installer bytes ' * 1000);
    Map<String, dynamic> api(String tag, {String? digest}) => {
      'tag_name': tag, 'name': '', 'body': 'שלום', 'published_at': '2026-12-01T00:00:00Z', 'prerelease': false, 'html_url': '',
      'assets': [
        {'id': tag.hashCode, 'name': 'App-$tag-x64.exe', 'size': body.length, 'state': 'uploaded', 'updated_at': tag,
          'url': 'https://api.test/asset', 'browser_download_url': 'https://dl.test/a', 'digest': 'sha256:${digest ?? sha256.convert(body)}'},
      ],
    };
    http.Response json(Object o, [int status = 200, Map<String, String> h = const {}]) =>
        http.Response.bytes(utf8.encode(jsonEncode(o)), status, headers: h);

    UpdateService service(MockClientHandler h) => UpdateService(
      store: Store(dir), client: MockClient(h), downloadRoot: Directory('${dir.path}/dl'));

    void track(Store s) => s.edit((d) => d.repos.add(TrackedRepo(owner: 'O', name: 'R', chosenAsset: 'App-1.0-x64.exe', chosenTag: '1.0', autoDownload: true)));

    test('reports a release once, downloads it, then sees the next', () async {
      var tag = '1.1';
      final s = service((q) async => q.url.path.endsWith('/latest') ? json(api(tag)) : http.Response.bytes(body, 200));
      track(s.store);
      expect((await s.checkAll()).fresh.single.latest!.notes, 'שלום');
      expect((await s.checkAll()).fresh, isEmpty);
      expect(s.pendingAutoDownloads(), hasLength(1));
      final f = await s.download('o/r');
      expect(f!.readAsBytesSync(), body);
      expect(statusOf(s.store.read().find('o/r')!), RepoStatus.downloaded);
      expect(s.pendingAutoDownloads(), isEmpty);
      s.store.editRepo('o/r', (r) => r.installedKey = r.downloadedKey);
      expect(statusOf(s.store.read().find('o/r')!), RepoStatus.upToDate);
      tag = '1.2';
      expect((await s.checkAll()).fresh, hasLength(1));
      expect(statusOf(s.store.read().find('o/r')!), RepoStatus.updateAvailable);
    });

    test('rejects a file with the wrong hash', () async {
      final s = service((q) async => q.url.path.endsWith('/latest') ? json(api('1.1', digest: '00')) : http.Response.bytes(body, 200));
      track(s.store);
      await s.checkAll();
      await expectLater(s.download('o/r'), throwsA(isA<GitHubException>().having((e) => e.kind, 'kind', ErrorKind.corrupt)));
      expect(dir.listSync(recursive: true).whereType<File>().where((f) => f.path.contains('dl')), isEmpty);
    });

    test('resumes a partial download', () async {
      String? range;
      final s = service((q) async {
        if (q.url.path.endsWith('/latest')) return json(api('1.1'));
        range = q.headers['Range'];
        return http.Response.bytes(body.sublist(100), 206);
      });
      track(s.store);
      await s.checkAll();
      final r = s.store.read().find('o/r')!;
      final part = File('${s.folderFor(r).path}/.${currentAsset(r)!.id}.part');
      part.parent.createSync(recursive: true);
      part.writeAsBytesSync(body.sublist(0, 100));
      expect((await s.download('o/r'))!.readAsBytesSync(), body);
      expect(range, 'bytes=100-');
    });

    test('token goes to the API only, never to the redirect target', () async {
      final seen = <String, String?>{};
      final s = service((q) async {
        seen[q.url.host] = q.headers['Authorization'];
        if (q.url.path.endsWith('/latest')) return json(api('1.1'));
        if (q.url.host == 'api.test') return http.Response('', 302, headers: {'location': 'https://storage.test/f'});
        return http.Response.bytes(body, 200);
      });
      track(s.store);
      s.store.edit((d) => d.settings.token = 'tok');
      await s.checkAll();
      await s.download('o/r');
      expect(seen['api.test'], 'Bearer tok');
      expect(seen.containsKey('storage.test'), isTrue);
      expect(seen['storage.test'], isNull);
    });

    test('explains rate limits, missing repositories and missing releases', () async {
      Future<ErrorKind> kind(MockClientHandler h) async {
        final s = service(h);
        s.store.edit((d) => d.repos.clear());
        track(s.store);
        return (await s.checkAll()).firstError!.kind;
      }
      expect(await kind((q) async => json({}, 403, {'x-ratelimit-remaining': '0'})), ErrorKind.rateLimited);
      expect(await kind((q) async => json({}, 404)), ErrorKind.notFound);
      expect(await kind((q) async => q.url.path.endsWith('/latest') ? json({}, 404) : json([])), ErrorKind.noReleases);
      expect(await kind((q) async => throw const SocketException('x')), ErrorKind.offline);
    });

    test('going back to an older version holds only the version left behind', () async {
      var tag = '1.2';
      final s = service((r) async => r.url.host == 'dl.test' ? http.Response.bytes(body, 200) : json(api(tag)));
      track(s.store);
      s.store.editRepo('o/r', (r) => r.autoInstall = true);
      await s.checkAll();
      await s.download('o/r');
      expect(s.pendingAutoInstalls(), hasLength(1));
      s.store.editRepo('o/r', (r) => r.autoInstallTried = r.downloadedKey);
      expect(s.pendingAutoInstalls(), isEmpty);

      final old = Release.fromApi(api('1.1'));
      final file = await s.download('o/r', version: old);
      expect(file!.path, contains('App-1.1-x64.exe'));
      final r = s.store.read().find('o/r')!;
      expect(tagOfKey(r.downloadedKey!), '1.1');
      expect(statusOf(r), RepoStatus.updateAvailable);
      expect(s.pendingAutoDownloads(), isEmpty);
      expect(s.pendingAutoInstalls(), isEmpty);

      tag = '1.3';
      await s.checkAll();
      expect(s.pendingAutoDownloads(), hasLength(1));
      await s.download('o/r');
      expect(s.store.read().find('o/r')!.skippedKey, isNull);
    });

    test('starred repositories come from every page', () async {
      final s = service((r) async {
        final page = int.parse(r.url.queryParameters['page']!);
        expect(r.url.path, '/users/dana/starred');
        return json([
          for (var i = 0; i < (page < 3 ? 100 : 5); i++)
            {'name': 'r$page-$i', 'owner': {'login': 'o'}, 'stargazers_count': 3},
        ]);
      });
      expect(await s.api.starred('dana'), hasLength(205));
    });

    test('archived repositories are left alone until they return', () async {
      var asked = 0;
      final s = service((_) async {
        asked++;
        return json(api('1.1'));
      });
      track(s.store);
      s.store.editRepo('o/r', (r) => r.archived = true);
      expect((await s.checkAll()).fresh, isEmpty);
      expect(asked, 0);
      await s.checkOne('o/r');
      expect(s.pendingAutoDownloads(), isEmpty);
      s.store.editRepo('o/r', (r) => r.archived = false);
      expect(s.pendingAutoDownloads(), hasLength(1));
    });

    test('categories are kept, and a file from an older version has none', () {
      final s = Store(dir);
      track(s);
      s.edit((d) {
        d.categories.addAll(['ב', 'א']);
        d.repos.single.category = 'א';
      });
      expect(s.read().categories, ['ב', 'א']);
      expect(s.read().repos.single.category, 'א');
      final old = s.read().toJson()..remove('categories');
      (old['repos'] as List).cast<Map<String, dynamic>>().single
        ..remove('category')
        ..remove('favorite')
        ..remove('archived');
      final read = StoreData.fromJson(old);
      expect((read.categories.length, read.repos.single.category, read.repos.single.archived), (0, '', false));
    });

    test('repositories of a user, copies last, and their newest release', () async {
      final s = service((q) async => switch (q.url.path) {
        '/search/users' => json({'items': [{'login': 'dana', 'avatar_url': 'x'}]}),
        '/users/dana/repos' => json([
          for (final (n, fork) in [('copy', true), ('app', false)])
            {'name': n, 'fork': fork, 'owner': {'login': 'dana'}},
        ]),
        '/repos/dana/app/releases' => json([
          {...api('3'), 'draft': true},
          {...api('2-beta'), 'prerelease': true},
          api('1'),
        ]),
        '/repos/dana/copy/releases' => json([{...api('0.1'), 'prerelease': true}]),
        _ => json([]),
      });
      expect((await s.api.searchUsers('dan')).single.login, 'dana');
      expect([for (final r in await s.api.reposOf('dana')) r.name], ['app', 'copy']);
      expect((await s.api.newestRelease('dana', 'app'))!.tag, '1');
      expect((await s.api.newestRelease('dana', 'copy'))!.tag, '0.1');
      expect(await s.api.newestRelease('dana', 'none'), isNull);
    });

    test('an unreadable state file is kept aside', () {
      File('${dir.path}/store.json').writeAsStringSync('{oops');
      expect(Store(dir).read().repos, isEmpty);
      expect(dir.listSync().single.path, contains('broken'));
    });
  });

  test('releases since the installed version', () {
    final history = [for (final t in ['4', '3', '2', '1']) rel(t, ['a.exe'])];
    List<String> since(String? installed, {String? downloaded}) => [
      for (final r in releasesSince(
        TrackedRepo(owner: 'o', name: 'r', latest: history.first, installedKey: installed, downloadedKey: downloaded),
        history,
      ))
        r.tag,
    ];
    expect(since('1@t'), ['4', '3', '2']);
    expect(since('3@t'), isEmpty);
    expect(since('4@t'), isEmpty);
    expect(since('0@t'), isEmpty);
    expect(since(null), isEmpty);
    expect(since(null, downloaded: '2@t'), ['4', '3']);
    expect(since(null, downloaded: '4@t'), isEmpty);
  });

  test('a saved list loads again, without what belongs to the device', () {
    final text = encodeBackup([
      TrackedRepo(owner: 'O', name: 'R', chosenAsset: 'a-1.exe', chosenTag: '1', autoDownload: true, notify: false, installedKey: '1@t', downloadedPath: 'C:/x', category: 'כלים', favorite: true, archived: true),
    ], ['ריקה', 'כלים']);
    expect(text, isNot(contains('C:/x')));
    final saved = decodeBackup(text);
    expect(saved.categories, ['ריקה', 'כלים']);
    final r = saved.repos.single;
    expect((r.category, r.favorite, r.archived), ('כלים', true, true));
    expect((r.fullName, r.chosenAsset, r.chosenTag, r.autoDownload, r.autoInstall, r.notify, r.installedKey), ('O/R', 'a-1.exe', '1', true, false, false, null));
    for (final bad in ['', '[]', '{}', '{"app":"GitStore"}', '{"app":"GitStore","repos":[{"repo":1}]}']) {
      expect(() => decodeBackup(bad), throwsFormatException);
    }
    expect(decodeBackup('{"app":"GitStore","repos":[{"repo":"../../etc"}]}').repos, isEmpty);
    // Saved by 1.3.0.
    final old = decodeBackup('{"app":"GitStore","repos":[{"repo":"a/b"}]}');
    expect((old.repos.single.category, old.repos.single.archived, old.categories.length), ('', false, 0));
  });

  test('file names cannot escape the folder', () {
    expect(safeFileName('../../x.exe'), isNot(contains('/')));
    expect(safeFileName('nul.txt'), '_nul.txt');
  });
}
