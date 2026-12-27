import 'dart:convert';

import 'models.dart';
import 'repo_link.dart';

/// The list of repositories and what was chosen for each, without what belongs
/// to one device: downloads, installed versions, access token and keys.
String encodeBackup(List<TrackedRepo> repos, List<String> categories) => const JsonEncoder.withIndent('  ').convert({
  'app': 'GitStore',
  'format': 1,
  'categories': categories,
  'repos': [
    for (final r in repos)
      {
        'repo': r.fullName,
        'description': r.description,
        'avatarUrl': r.avatarUrl,
        'chosenAsset': r.chosenAsset,
        'chosenTag': r.chosenTag,
        'includePrerelease': r.includePrerelease,
        'autoDownload': r.autoDownload,
        'autoInstall': r.autoInstall,
        'notify': r.notify,
        'category': r.category,
        'favorite': r.favorite,
        'archived': r.archived,
      },
  ],
});

/// Throws [FormatException] when [text] is not such a list.
({List<TrackedRepo> repos, List<String> categories}) decodeBackup(String text) {
  try {
    final j = jsonDecode(text) as Map;
    if (j['app'] != 'GitStore') throw const FormatException();
    final repos = [
      for (final r in j['repos'] as List)
        if (parseRepoLink((r as Map)['repo'] as String) case (:final owner, :final name))
          TrackedRepo(
            owner: owner,
            name: name,
            description: (r['description'] as String?) ?? '',
            avatarUrl: (r['avatarUrl'] as String?) ?? '',
            chosenAsset: r['chosenAsset'] as String?,
            chosenTag: r['chosenTag'] as String?,
            includePrerelease: (r['includePrerelease'] as bool?) ?? false,
            autoDownload: (r['autoDownload'] as bool?) ?? false,
            autoInstall: (r['autoInstall'] as bool?) ?? false,
            notify: (r['notify'] as bool?) ?? true,
            category: (r['category'] as String?) ?? '',
            favorite: (r['favorite'] as bool?) ?? false,
            archived: (r['archived'] as bool?) ?? false,
          ),
    ];
    final categories = {
      for (final c in j['categories'] as List? ?? const []) c as String,
      for (final r in repos) r.category,
    }..remove('');
    return (repos: repos, categories: categories.toList());
  } on TypeError {
    throw const FormatException();
  }
}
