import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'models.dart';

/// All saved state, in one JSON file.
///
/// On Android the background worker runs in another isolate, so nobody keeps a
/// long-lived copy: every change re-reads the file, applies one edit and
/// replaces the file, all synchronously.
class Store {
  Store(this.directory);

  final Directory directory;

  File get _file => File(p.join(directory.path, 'store.json'));

  DateTime? get modified {
    final s = _file.statSync();
    return s.type == FileSystemEntityType.notFound ? null : s.modified;
  }

  StoreData read() {
    if (!_file.existsSync()) return StoreData(AppSettings(), []);
    try {
      return StoreData.fromJson(
        (jsonDecode(_file.readAsStringSync()) as Map).cast<String, dynamic>(),
      );
    } catch (_) {
      // Keep the unreadable file for inspection instead of overwriting it.
      _file.renameSync('${_file.path}.broken-${DateTime.now().millisecondsSinceEpoch}');
      return StoreData(AppSettings(), []);
    }
  }

  StoreData edit(void Function(StoreData data) change) {
    final data = read();
    change(data);
    directory.createSync(recursive: true);
    final tmp = File('${_file.path}.$pid-${identityHashCode(this)}.tmp');
    tmp.writeAsStringSync(jsonEncode(data.toJson()), flush: true);
    tmp.renameSync(_file.path);
    return data;
  }

  /// Applies [change] only if the repository is still tracked.
  StoreData editRepo(String id, void Function(TrackedRepo repo) change) => edit((d) {
    final repo = d.find(id);
    if (repo != null) change(repo);
  });
}

class StoreData {
  StoreData(this.settings, this.repos, [List<String>? categories]) : categories = categories ?? [];

  final AppSettings settings;
  final List<TrackedRepo> repos;

  /// The user's categories, in the order they are shown, empty ones included.
  final List<String> categories;

  TrackedRepo? find(String id) {
    for (final r in repos) {
      if (r.id == id) return r;
    }
    return null;
  }

  factory StoreData.fromJson(Map<String, dynamic> j) => StoreData(
    AppSettings.fromJson((j['settings'] as Map).cast<String, dynamic>()),
    [for (final r in j['repos'] as List) TrackedRepo.fromJson((r as Map).cast<String, dynamic>())],
    [...(j['categories'] as List? ?? const []).cast<String>()],
  );

  Map<String, dynamic> toJson() => {
    'settings': settings.toJson(),
    'repos': [for (final r in repos) r.toJson()],
    'categories': categories,
  };
}
