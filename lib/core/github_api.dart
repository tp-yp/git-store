import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'models.dart';

enum ErrorKind { offline, notFound, noReleases, rateLimited, badToken, server, corrupt, disk }

class GitHubException implements Exception {
  GitHubException(this.kind, {this.retryAt});
  final ErrorKind kind;
  final DateTime? retryAt;
  @override
  String toString() => 'GitHubException(${kind.name})';
}

class RepoInfo {
  const RepoInfo(this.owner, this.name, this.description, this.avatarUrl, [this.stars = 0]);

  factory RepoInfo.fromApi(Map<String, dynamic> j) {
    final o = (j['owner'] as Map).cast<String, dynamic>();
    return RepoInfo(
      o['login'] as String,
      j['name'] as String,
      (j['description'] as String?) ?? '',
      (o['avatar_url'] as String?) ?? '',
      (j['stargazers_count'] as int?) ?? 0,
    );
  }

  final String owner;
  final String name;
  final String description;
  final String avatarUrl;
  final int stars;

  String get id => '$owner/$name'.toLowerCase();
}

class GitHubUser {
  const GitHubUser(this.login, this.avatarUrl);
  final String login;
  final String avatarUrl;
}

class GitHubApi {
  GitHubApi(this._client, {this.token = '', this.baseUrl = defaultBaseUrl});

  /// Overridable at build time so the app can be tested against a fake server.
  static const defaultBaseUrl = String.fromEnvironment(
    'GITHUB_API',
    defaultValue: 'https://api.github.com',
  );

  final http.Client _client;
  final String token;
  final String baseUrl;

  Map<String, String> get _headers => {
    'Accept': 'application/vnd.github+json',
    'X-GitHub-Api-Version': '2022-11-28',
    'User-Agent': 'GitStore',
    if (token.isNotEmpty) 'Authorization': 'Bearer $token',
  };

  Future<dynamic> _get(String path) async {
    final http.Response r;
    try {
      r = await _client
          .get(Uri.parse('$baseUrl$path'), headers: _headers)
          .timeout(const Duration(seconds: 25));
    } on TimeoutException {
      throw GitHubException(ErrorKind.offline);
    } on IOException {
      throw GitHubException(ErrorKind.offline);
    } on http.ClientException {
      throw GitHubException(ErrorKind.offline);
    }
    switch (r.statusCode) {
      case 200:
        return jsonDecode(utf8.decode(r.bodyBytes));
      case 401:
        throw GitHubException(ErrorKind.badToken);
      case 404 || 451:
        throw GitHubException(ErrorKind.notFound);
      case 403 || 429:
        final limited = r.statusCode == 429 ||
            r.headers['x-ratelimit-remaining'] == '0' ||
            r.headers.containsKey('retry-after');
        if (!limited) throw GitHubException(ErrorKind.notFound);
        final reset = int.tryParse(r.headers['x-ratelimit-reset'] ?? '');
        throw GitHubException(
          ErrorKind.rateLimited,
          retryAt: reset == null ? null : DateTime.fromMillisecondsSinceEpoch(reset * 1000),
        );
      default:
        throw GitHubException(ErrorKind.server);
    }
  }

  /// Also resolves renamed repositories to their current name.
  Future<RepoInfo> repo(String owner, String name) async =>
      RepoInfo.fromApi((await _get('/repos/$owner/$name') as Map).cast<String, dynamic>());

  Future<List<RepoInfo>> search(String text) async {
    final j = await _get('/search/repositories?per_page=30&q=${Uri.encodeQueryComponent(text)}') as Map;
    return _repos(j['items'] as List);
  }

  /// Repositories starred by [user], or by the owner of the token when empty.
  /// GitHub lists 100 at a time; [most] keeps this from using up the quota.
  Future<List<RepoInfo>> starred(String user, {int most = 1000}) async {
    final base = user.isEmpty ? '/user/starred' : '/users/${Uri.encodeComponent(user)}/starred';
    final all = <RepoInfo>[];
    for (var page = 1; all.length < most; page++) {
      final list = await _get('$base?per_page=100&page=$page') as List;
      all.addAll(_repos(list));
      if (list.length < 100) break;
    }
    return all;
  }

  /// Users and organizations.
  Future<List<GitHubUser>> searchUsers(String text) async {
    final j = await _get('/search/users?per_page=20&q=${Uri.encodeQueryComponent(text)}') as Map;
    return [
      for (final u in j['items'] as List)
        GitHubUser((u as Map)['login'] as String, (u['avatar_url'] as String?) ?? ''),
    ];
  }

  /// Public repositories of [user], the ones with recent work first and copies
  /// of other people's repositories last.
  Future<List<RepoInfo>> reposOf(String user, {int most = 1000}) async {
    final own = <dynamic>[], forks = <dynamic>[];
    for (var page = 1; own.length + forks.length < most; page++) {
      final list =
          await _get('/users/${Uri.encodeComponent(user)}/repos?sort=pushed&per_page=100&page=$page') as List;
      for (final r in list) {
        ((r as Map)['fork'] == true ? forks : own).add(r);
      }
      if (list.length < 100) break;
    }
    return _repos([...own, ...forks]);
  }

  /// The newest full release, or else the newest pre-release, in one request.
  /// Null when there is none.
  Future<Release?> newestRelease(String owner, String name) async {
    final list = [
      for (final j in await _get('/repos/$owner/$name/releases?per_page=10') as List)
        if ((j as Map)['draft'] != true) Release.fromApi(j.cast<String, dynamic>()),
    ];
    return list.where((r) => !r.prerelease).firstOrNull ?? list.firstOrNull;
  }

  static List<RepoInfo> _repos(List list) => [
    for (final j in list) RepoInfo.fromApi((j as Map).cast<String, dynamic>()),
  ];

  /// Newest first, as GitHub orders them.
  Future<List<Release>> releases(String owner, String name, {bool includePrerelease = false}) async {
    final list = await _get('/repos/$owner/$name/releases?per_page=50') as List;
    return [
      for (final j in list)
        if ((j as Map)['draft'] != true && (includePrerelease || j['prerelease'] != true))
          Release.fromApi(j.cast<String, dynamic>()),
    ];
  }

  Future<Release> latestRelease(String owner, String name, {bool includePrerelease = false}) async {
    if (!includePrerelease) {
      try {
        final j = await _get('/repos/$owner/$name/releases/latest') as Map;
        return Release.fromApi(j.cast<String, dynamic>());
      } on GitHubException catch (e) {
        // GitHub answers 404 both for a missing repository and for one with no
        // full release. Asking for the list tells them apart.
        if (e.kind != ErrorKind.notFound) rethrow;
        await _get('/repos/$owner/$name/releases?per_page=1');
        throw GitHubException(ErrorKind.noReleases);
      }
    }
    final list = await _get('/repos/$owner/$name/releases?per_page=20') as List;
    final releases = [
      for (final j in list)
        if ((j as Map)['draft'] != true) Release.fromApi(j.cast<String, dynamic>()),
    ];
    if (releases.isEmpty) throw GitHubException(ErrorKind.noReleases);
    final epoch = DateTime.fromMillisecondsSinceEpoch(0);
    return releases.reduce(
      (a, b) => (b.publishedAt ?? epoch).isAfter(a.publishedAt ?? epoch) ? b : a,
    );
  }
}
