import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:git_store/core/asset_matcher.dart';
import 'package:git_store/core/models.dart';
import 'package:git_store/core/store.dart';
import 'package:git_store/core/update_service.dart';
import 'package:http/http.dart' as http;

/// Talks to the real GitHub. Runs only when LIVE_GITHUB_TOKEN is set.
void main() {
  final token = Platform.environment['LIVE_GITHUB_TOKEN'] ?? '';
  test('follows a real repository and downloads from it', () async {
    final dir = Directory.systemTemp.createTempSync('gitstore-live');
    addTearDown(() => dir.deleteSync(recursive: true));
    final service = UpdateService(store: Store(dir), client: http.Client(), downloadRoot: dir);
    service.store.edit((d) => d.settings.token = token);

    final info = await service.api.repo('cli', 'cli');
    expect(info.name, 'cli');
    final release = await service.api.latestRelease('cli', 'cli');
    expect(
      sortForDevice(release.assets, TargetOs.windows, 'x64').first.name,
      contains('windows_amd64'),
    );
    expect((await service.api.searchUsers('cli')).map((u) => u.login), contains('cli'));
    expect((await service.api.reposOf('cli')).map((r) => r.id), contains('cli/cli'));
    expect((await service.api.newestRelease('cli', 'cli'))!.tag, startsWith('v'));
    // Picked from an old release, found in the current one. A small file.
    service.store.edit((d) => d.repos.add(TrackedRepo(
      owner: 'cli', name: 'cli', chosenAsset: 'gh_2.40.0_checksums.txt', chosenTag: 'v2.40.0')));
    expect((await service.checkAll()).fresh, hasLength(1));
    final withToken = await service.download('cli/cli');
    expect(withToken!.lengthSync(), greaterThan(100));
    service.store.edit((d) => d.settings.token = '');
    expect((await service.download('cli/cli'))!.readAsStringSync(), contains('windows_amd64'));
  }, skip: token.isEmpty ? 'LIVE_GITHUB_TOKEN is not set' : false);
}
