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
  const RepoInfo(this.owner, this.name, this.description, this.avatarUrl);
  final String owner;
  final String name;
  final String description;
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
  Future<RepoInfo> repo(String owner, String name) async {
    final j = (await _get('/repos/$owner/$name') as Map).cast<String, dynamic>();
    final o = (j['owner'] as Map).cast<String, dynamic>();
    return RepoInfo(
      o['login'] as String,
      j['name'] as String,
      (j['description'] as String?) ?? '',
      (o['avatar_url'] as String?) ?? '',
    );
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
