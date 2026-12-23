import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'github_api.dart';
import 'models.dart';

class DownloadCancelled implements Exception {}

class CancelToken {
  bool cancelled = false;
}

/// Makes a name from the internet safe as a single path component.
String safeFileName(String name) {
  var s = name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_').replaceAll(RegExp(r'[. ]+$'), '');
  if (RegExp(r'^(con|prn|aux|nul|com\d|lpt\d)(\.|$)', caseSensitive: false).hasMatch(s)) s = '_$s';
  return s.isEmpty ? '_' : s;
}

class Downloader {
  Downloader(this._client, {this.token = ''});

  final http.Client _client;
  final String token;

  /// Downloads into [folder], resuming an interrupted attempt, and returns the
  /// finished file. The file appears under its real name only once its size and
  /// (when GitHub publishes one) its SHA-256 have been verified.
  Future<File> download(
    ReleaseAsset asset,
    Directory folder, {
    void Function(int received, int total)? onProgress,
    CancelToken? cancel,
  }) async {
    try {
      folder.createSync(recursive: true);
      final part = File(p.join(folder.path, '.${asset.id}.part'));
      await _fetch(asset, part, onProgress, cancel);
      if (asset.size > 0 && part.lengthSync() != asset.size) {
        part.deleteSync();
        throw GitHubException(ErrorKind.corrupt);
      }
      if (asset.sha256 != null) {
        final digest = await sha256.bind(part.openRead()).first;
        if (digest.toString() != asset.sha256) {
          part.deleteSync();
          throw GitHubException(ErrorKind.corrupt);
        }
      }
      final target = File(p.join(folder.path, safeFileName(asset.name)));
      if (target.existsSync()) target.deleteSync();
      return part.renameSync(target.path);
    } on FileSystemException {
      throw GitHubException(ErrorKind.disk);
    } on TimeoutException {
      throw GitHubException(ErrorKind.offline);
    } on IOException {
      throw GitHubException(ErrorKind.offline);
    } on http.ClientException {
      throw GitHubException(ErrorKind.offline);
    }
  }

  Future<void> _fetch(
    ReleaseAsset asset,
    File part,
    void Function(int, int)? onProgress,
    CancelToken? cancel,
  ) async {
    var have = part.existsSync() ? part.lengthSync() : 0;
    if (asset.size > 0 && have == asset.size) return;
    if (asset.size > 0 && have > asset.size) {
      part.deleteSync();
      have = 0;
    }
    final response = await _open(asset, have);
    if (response.statusCode != 206) have = 0;
    final sink = part.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
    try {
      await for (final chunk in response.stream.timeout(const Duration(seconds: 60))) {
        if (cancel?.cancelled ?? false) throw DownloadCancelled();
        sink.add(chunk);
        have += chunk.length;
        onProgress?.call(have, asset.size);
        // Lets the disk keep up, so a large file is not buffered in memory.
        await sink.flush();
      }
    } finally {
      await sink.close();
    }
  }

  Future<http.StreamedResponse> _open(ReleaseAsset asset, int from) async {
    if (token.isNotEmpty && asset.apiUrl.isNotEmpty) {
      // Private repositories only serve files through the API address.
      final r = await _send(Uri.parse(asset.apiUrl), from, auth: true);
      if (r.statusCode == 200 || r.statusCode == 206) return r;
      await r.stream.listen(null).cancel();
    }
    final r = await _send(Uri.parse(asset.downloadUrl), from, auth: false);
    if (r.statusCode == 200 || r.statusCode == 206) return r;
    await r.stream.listen(null).cancel();
    throw GitHubException(r.statusCode == 404 ? ErrorKind.notFound : ErrorKind.server);
  }

  /// Follows redirects by hand so the token is only ever sent to GitHub's API
  /// and not to the storage host it redirects to.
  Future<http.StreamedResponse> _send(Uri url, int from, {required bool auth}) async {
    var current = url;
    for (var hop = 0; hop < 6; hop++) {
      final request = http.Request('GET', current)
        ..followRedirects = false
        ..headers['User-Agent'] = 'GitStore'
        ..headers['Accept'] = 'application/octet-stream';
      if (from > 0) request.headers['Range'] = 'bytes=$from-';
      if (auth && hop == 0) request.headers['Authorization'] = 'Bearer $token';
      final r = await _client.send(request).timeout(const Duration(seconds: 30));
      final location = r.headers['location'];
      if (r.statusCode < 300 || r.statusCode >= 400 || location == null) return r;
      await r.stream.listen(null).cancel();
      current = current.resolve(location);
    }
    throw GitHubException(ErrorKind.server);
  }
}
