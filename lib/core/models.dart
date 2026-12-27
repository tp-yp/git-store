/// Data classes. Everything here is plain JSON so that the UI and the Android
/// background worker can share one state file.
library;

class ReleaseAsset {
  const ReleaseAsset({
    required this.id,
    required this.name,
    required this.size,
    required this.downloadUrl,
    required this.apiUrl,
    required this.updatedAt,
    this.sha256,
  });

  final int id;
  final String name;
  final int size;
  final String downloadUrl;
  final String apiUrl;
  final String updatedAt;

  /// Lower-case hex digest published by GitHub, when there is one.
  final String? sha256;

  factory ReleaseAsset.fromApi(Map<String, dynamic> j) {
    final digest = j['digest'] as String?;
    return ReleaseAsset(
      id: j['id'] as int,
      name: j['name'] as String,
      size: (j['size'] as int?) ?? 0,
      downloadUrl: j['browser_download_url'] as String,
      apiUrl: (j['url'] as String?) ?? '',
      updatedAt: (j['updated_at'] as String?) ?? '',
      sha256: digest != null && digest.startsWith('sha256:')
          ? digest.substring(7).toLowerCase()
          : null,
    );
  }

  factory ReleaseAsset.fromJson(Map<String, dynamic> j) => ReleaseAsset(
    id: j['id'] as int,
    name: j['name'] as String,
    size: j['size'] as int,
    downloadUrl: j['downloadUrl'] as String,
    apiUrl: j['apiUrl'] as String,
    updatedAt: j['updatedAt'] as String,
    sha256: j['sha256'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'size': size,
    'downloadUrl': downloadUrl,
    'apiUrl': apiUrl,
    'updatedAt': updatedAt,
    'sha256': sha256,
  };
}

class Release {
  const Release({
    required this.tag,
    required this.title,
    required this.notes,
    required this.publishedAt,
    required this.prerelease,
    required this.htmlUrl,
    required this.assets,
  });

  final String tag;
  final String title;
  final String notes;
  final DateTime? publishedAt;
  final bool prerelease;
  final String htmlUrl;
  final List<ReleaseAsset> assets;

  factory Release.fromApi(Map<String, dynamic> j) {
    final tag = j['tag_name'] as String;
    final name = (j['name'] as String?)?.trim() ?? '';
    return Release(
      tag: tag,
      title: name.isEmpty ? tag : name,
      notes: (j['body'] as String?) ?? '',
      publishedAt: DateTime.tryParse((j['published_at'] as String?) ?? ''),
      prerelease: (j['prerelease'] as bool?) ?? false,
      htmlUrl: (j['html_url'] as String?) ?? '',
      assets: [
        for (final a in (j['assets'] as List? ?? const []))
          // An asset that is still uploading cannot be downloaded yet.
          if ((a as Map)['state'] == null || a['state'] == 'uploaded')
            ReleaseAsset.fromApi(a.cast<String, dynamic>()),
      ],
    );
  }

  factory Release.fromJson(Map<String, dynamic> j) => Release(
    tag: j['tag'] as String,
    title: j['title'] as String,
    notes: j['notes'] as String,
    publishedAt: DateTime.tryParse((j['publishedAt'] as String?) ?? ''),
    prerelease: j['prerelease'] as bool,
    htmlUrl: j['htmlUrl'] as String,
    assets: [
      for (final a in j['assets'] as List)
        ReleaseAsset.fromJson((a as Map).cast<String, dynamic>()),
    ],
  );

  Map<String, dynamic> toJson() => {
    'tag': tag,
    'title': title,
    'notes': notes,
    'publishedAt': publishedAt?.toIso8601String(),
    'prerelease': prerelease,
    'htmlUrl': htmlUrl,
    'assets': [for (final a in assets) a.toJson()],
  };
}

/// Identifies one concrete file. Includes the upload time because projects
/// with a rolling "nightly" tag replace the file without changing the tag.
String versionKey(Release release, ReleaseAsset asset) =>
    '${release.tag}@${asset.updatedAt}';

String tagOfKey(String key) {
  final at = key.lastIndexOf('@');
  return at < 0 ? key : key.substring(0, at);
}

class TrackedRepo {
  TrackedRepo({
    required this.owner,
    required this.name,
    this.description = '',
    this.avatarUrl = '',
    this.chosenAsset,
    this.chosenTag,
    this.includePrerelease = false,
    this.autoDownload = false,
    this.notify = true,
    this.latest,
    this.lastChecked,
    this.error,
    this.notifiedKey,
    this.downloadedKey,
    this.downloadedPath,
    this.installedKey,
    this.packageName,
    this.packageVersionCode,
    this.translatedFrom,
    this.translatedText,
    this.translatedBy,
    this.autoInstall = false,
    this.skippedKey,
    this.autoInstallTried,
    this.category = '',
    this.favorite = false,
    this.archived = false,
  });

  final String owner;
  final String name;
  String description;
  String avatarUrl;

  /// The file name the user picked, and the tag it was picked from. Together
  /// they define which file to look for in later releases.
  String? chosenAsset;
  String? chosenTag;

  bool includePrerelease;
  bool autoDownload;
  bool notify;

  /// Android: updates are installed without asking, where the system allows it.
  bool autoInstall;

  /// One of the user's categories, or empty for "general".
  String category;

  /// Shown before the others.
  bool favorite;

  /// Kept aside: not checked, downloaded or announced until it is taken out.
  bool archived;

  Release? latest;
  DateTime? lastChecked;

  /// Name of an [ErrorKind], or null when the last check succeeded.
  String? error;

  String? notifiedKey;
  String? downloadedKey;
  String? downloadedPath;
  String? installedKey;

  /// The version that was the newest when the user chose to go back to an older
  /// one. It is not downloaded again on its own; the next release is.
  String? skippedKey;

  /// The version whose automatic installation was already tried.
  String? autoInstallTried;

  /// Android only: read from the downloaded APK.
  String? packageName;
  int? packageVersionCode;

  /// Hebrew release notes, the fingerprint of the notes they were made from, and
  /// what made them: 'gemini' or 'device'.
  String? translatedFrom;
  String? translatedText;
  String? translatedBy;

  String get id => '$owner/$name'.toLowerCase();
  String get fullName => '$owner/$name';
  String get url => 'https://github.com/$owner/$name';

  factory TrackedRepo.fromJson(Map<String, dynamic> j) => TrackedRepo(
    owner: j['owner'] as String,
    name: j['name'] as String,
    description: (j['description'] as String?) ?? '',
    avatarUrl: (j['avatarUrl'] as String?) ?? '',
    chosenAsset: j['chosenAsset'] as String?,
    chosenTag: j['chosenTag'] as String?,
    includePrerelease: (j['includePrerelease'] as bool?) ?? false,
    autoDownload: (j['autoDownload'] as bool?) ?? false,
    notify: (j['notify'] as bool?) ?? true,
    latest: j['latest'] == null
        ? null
        : Release.fromJson((j['latest'] as Map).cast<String, dynamic>()),
    lastChecked: DateTime.tryParse((j['lastChecked'] as String?) ?? ''),
    error: j['error'] as String?,
    notifiedKey: j['notifiedKey'] as String?,
    downloadedKey: j['downloadedKey'] as String?,
    downloadedPath: j['downloadedPath'] as String?,
    installedKey: j['installedKey'] as String?,
    packageName: j['packageName'] as String?,
    packageVersionCode: j['packageVersionCode'] as int?,
    translatedFrom: j['translatedFrom'] as String?,
    translatedText: j['translatedText'] as String?,
    translatedBy: j['translatedBy'] as String?,
    autoInstall: (j['autoInstall'] as bool?) ?? false,
    skippedKey: j['skippedKey'] as String?,
    autoInstallTried: j['autoInstallTried'] as String?,
    category: (j['category'] as String?) ?? '',
    favorite: (j['favorite'] as bool?) ?? false,
    archived: (j['archived'] as bool?) ?? false,
  );

  Map<String, dynamic> toJson() => {
    'owner': owner,
    'name': name,
    'description': description,
    'avatarUrl': avatarUrl,
    'chosenAsset': chosenAsset,
    'chosenTag': chosenTag,
    'includePrerelease': includePrerelease,
    'autoDownload': autoDownload,
    'notify': notify,
    'latest': latest?.toJson(),
    'lastChecked': lastChecked?.toIso8601String(),
    'error': error,
    'notifiedKey': notifiedKey,
    'downloadedKey': downloadedKey,
    'downloadedPath': downloadedPath,
    'installedKey': installedKey,
    'packageName': packageName,
    'packageVersionCode': packageVersionCode,
    'translatedFrom': translatedFrom,
    'translatedText': translatedText,
    'translatedBy': translatedBy,
    'autoInstall': autoInstall,
    'skippedKey': skippedKey,
    'autoInstallTried': autoInstallTried,
    'category': category,
    'favorite': favorite,
    'archived': archived,
  };
}

class AppSettings {
  AppSettings({
    this.language = 'he',
    this.theme = 'system',
    this.checkHours = 6,
    this.background = true,
    this.autoStart = false,
    this.wifiOnly = true,
    this.deleteOld = false,
    this.token = '',
    this.autoTranslate = false,
    this.geminiKey = '',
    this.permissionsAsked = false,
    this.lastBackground,
  });

  String language;
  String theme;
  int checkHours;
  bool background;
  bool autoStart;
  bool wifiOnly;
  bool deleteOld;
  String token;
  bool autoTranslate;
  String geminiKey;

  /// Android: the background permissions were explained and asked for once.
  bool permissionsAsked;

  /// Android: when the system last let the background check run.
  DateTime? lastBackground;

  factory AppSettings.fromJson(Map<String, dynamic> j) => AppSettings(
    language: (j['language'] as String?) ?? 'he',
    theme: (j['theme'] as String?) ?? 'system',
    checkHours: (j['checkHours'] as int?) ?? 6,
    background: (j['background'] as bool?) ?? true,
    autoStart: (j['autoStart'] as bool?) ?? false,
    wifiOnly: (j['wifiOnly'] as bool?) ?? true,
    deleteOld: (j['deleteOld'] as bool?) ?? false,
    token: (j['token'] as String?) ?? '',
    autoTranslate: (j['autoTranslate'] as bool?) ?? false,
    geminiKey: (j['geminiKey'] as String?) ?? '',
    permissionsAsked: (j['permissionsAsked'] as bool?) ?? false,
    lastBackground: DateTime.tryParse((j['lastBackground'] as String?) ?? ''),
  );

  Map<String, dynamic> toJson() => {
    'language': language,
    'theme': theme,
    'checkHours': checkHours,
    'background': background,
    'autoStart': autoStart,
    'wifiOnly': wifiOnly,
    'deleteOld': deleteOld,
    'token': token,
    'autoTranslate': autoTranslate,
    'geminiKey': geminiKey,
    'permissionsAsked': permissionsAsked,
    'lastBackground': lastBackground?.toIso8601String(),
  };
}
