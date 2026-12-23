
/// Finds "the same file" in a newer release: `App-1.2.0-x64.exe` was picked
/// once, so `App-1.3.0-x64.exe` is what the user wants next time.
library;

import 'models.dart';

enum TargetOs { windows, android, linux, macos }

const _archAliases = <String, List<String>>{
  // Order matters: longer spellings first.
  'arm64': ['arm64-v8a', 'arm64_v8a', 'aarch64', 'arm64'],
  'armv7': ['armeabi-v7a', 'armeabi_v7a', 'armeabi', 'armv7l', 'armv7', 'armhf', 'arm32'],
  'x64': ['x86_64', 'x86-64', 'amd64', 'xx64', 'x64', 'win64', 'linux64', '64bit', '64-bit'],
  'x86': ['x86_32', 'i386', 'i686', 'x86', 'win32', 'ia32', '32bit', '32-bit'],
};

final Map<String, RegExp> _archPatterns = {
  for (final e in _archAliases.entries)
    e.key: RegExp('(?<![a-z0-9])(?:${e.value.map(RegExp.escape).join('|')})(?![a-z0-9])'),
};

const _doubleExtensions = ['.tar.gz', '.tar.xz', '.tar.bz2', '.tar.zst'];

String extensionOf(String name) {
  final n = name.toLowerCase();
  for (final e in _doubleExtensions) {
    if (n.endsWith(e)) return e;
  }
  final dot = n.lastIndexOf('.');
  if (dot <= 0) return '';
  final ext = n.substring(dot);
  return RegExp(r'^\.[a-z][a-z0-9]{0,11}$').hasMatch(ext) ? ext : '';
}

String? archOf(String name) {
  final n = name.toLowerCase();
  for (final e in _archPatterns.entries) {
    if (e.value.hasMatch(n)) return e.key;
  }
  return null;
}

TargetOs? osOf(String name) {
  final n = name.toLowerCase();
  switch (extensionOf(n)) {
    case '.exe' || '.msi' || '.msix' || '.msixbundle' || '.appx':
      return TargetOs.windows;
    case '.apk' || '.apks' || '.xapk' || '.aab':
      return TargetOs.android;
    case '.appimage' || '.deb' || '.rpm' || '.flatpak' || '.snap':
      return TargetOs.linux;
    case '.dmg' || '.pkg':
      return TargetOs.macos;
  }
  if (RegExp(r'android').hasMatch(n)) return TargetOs.android;
  if (RegExp(r'darwin|macos|mac-|osx|apple').hasMatch(n)) return TargetOs.macos;
  if (RegExp(r'windows|(?<![a-z])win(?![a-z])|win32|win64').hasMatch(n)) {
    return TargetOs.windows;
  }
  if (RegExp(r'linux|ubuntu|debian|fedora').hasMatch(n)) return TargetOs.linux;
  return null;
}

/// Checksums, signatures and updater metadata: never what a person installs.
bool isAuxiliary(String name) {
  final n = name.toLowerCase();
  return RegExp(
        r'\.(sha\d*|sha\d+sum|md5|asc|sig|minisig|pem|blockmap|yml|yaml|json|txt|sbom|intoto\.jsonl|zsync|idsig)$',
      ).hasMatch(n) ||
      n.contains('checksum') ||
      n.contains('sha256sums');
}

/// The file name with everything that changes between versions replaced by `#`.
String nameTemplate(String name, String tag) {
  var n = name.toLowerCase();
  // Shield architecture words, whose digits are not versions. The markers are
  // private-use characters, so they cannot clash with a real name.
  var marker = 0xE000;
  final shielded = <String, String>{};
  void shield(RegExp pattern) {
    n = n.replaceAllMapped(pattern, (m) {
      final c = String.fromCharCode(marker++);
      shielded[c] = m[0]!;
      return c;
    });
  }

  for (final p in _archPatterns.values) {
    shield(p);
  }
  final digitsAt = tag.toLowerCase().indexOf(RegExp(r'\d'));
  final version = digitsAt < 0 ? tag.toLowerCase() : tag.toLowerCase().substring(digitsAt);
  for (final v in {tag.toLowerCase(), version, version.replaceAll('.', '_'), version.replaceAll('.', '-')}) {
    if (v.isEmpty || !v.contains(RegExp(r'\d'))) continue;
    n = n.replaceAll(RegExp('(?<![a-z0-9])v?${RegExp.escape(v)}(?![0-9])'), '#');
  }
  shield(RegExp(r'(?<![a-z0-9.])(?:32|64)(?![a-z0-9]|\.\d)'));
  final ext = extensionOf(n);
  var stem = n.substring(0, n.length - ext.length);
  stem = stem
      // commit hashes
      .replaceAll(RegExp(r'(?<![a-z0-9])(?=[a-f]*\d)[a-f0-9]{7,40}(?![a-z0-9])'), '#')
      // 1.2.3, v2, r1234, 1.2.3-beta.4
      .replaceAll(
        RegExp(r'(?<![a-z0-9])[vr]?\d+(?:[._]\d+)*(?:[-._]?(?:alpha|beta|rc|pre|preview|dev)(?:[-._]?\d+)*)?(?![a-z0-9])'),
        '#',
      )
      // app1.2.3 (glued to the name)
      .replaceAll(RegExp(r'\d+(?:\.\d+)+'), '#')
      .replaceAll(RegExp(r'#(?:[-._+]?#)+'), '#');
  final template = stem + ext;
  return template.split('').map((c) => shielded[c] ?? c).join();
}

Set<String> _tokens(String template) => template
    .split(RegExp(r'[^a-z0-9]+'))
    .where((t) => t.isNotEmpty)
    .toSet();

/// Words that make it a different product, not a renamed file.
const _variantWords = {
  '32', '64', 'setup', 'installer', 'install', 'portable', 'debug', 'universal', 'full', 'lite', 'mini', //
  'server', 'client', 'cli', 'gui', 'foss', 'fdroid', 'play', 'gplay', 'beta', 'offline', 'web', 'symbols',
};

/// Returns the file matching the user's earlier choice, or null when nothing
/// is close enough. Never crosses file type, architecture or system: asking
/// the user again is better than installing the wrong file.
ReleaseAsset? matchAsset({
  required Release release,
  required String? chosenAsset,
  required String? chosenTag,
}) {
  if (chosenAsset == null) return null;
  for (final a in release.assets) {
    if (a.name == chosenAsset) return a;
  }
  final want = nameTemplate(chosenAsset, chosenTag ?? '');
  final same = [
    for (final a in release.assets)
      if (nameTemplate(a.name, release.tag) == want) a,
  ];
  if (same.length == 1) return same.single;
  if (same.length > 1) return null;

  final ext = extensionOf(chosenAsset);
  final arch = archOf(chosenAsset);
  final os = osOf(chosenAsset);
  final wantTokens = _tokens(want);
  final scored = <(double, ReleaseAsset)>[];
  for (final a in release.assets) {
    if (extensionOf(a.name) != ext || archOf(a.name) != arch || osOf(a.name) != os) {
      continue;
    }
    final t = _tokens(nameTemplate(a.name, release.tag));
    final differing = wantTokens.union(t).difference(wantTokens.intersection(t));
    if (differing.any(_variantWords.contains)) continue;
    final union = wantTokens.union(t).length;
    if (union == 0) continue;
    scored.add((wantTokens.intersection(t).length / union, a));
  }
  scored.sort((a, b) => b.$1.compareTo(a.$1));
  if (scored.isEmpty || scored.first.$1 < 0.6) return null;
  if (scored.length > 1 && scored[1].$1 == scored.first.$1) return null;
  return scored.first.$2;
}

/// Higher is a better fit for this device. Zero or less means "not for it".
int suitability(String name, TargetOs os, String arch) {
  if (isAuxiliary(name)) return -100;
  final assetOs = osOf(name);
  final assetArch = archOf(name);
  if (assetOs != null && assetOs != os) return -50;
  var score = assetOs == os ? 50 : 0;
  if (assetArch == arch) {
    score += 30;
  } else if (assetArch == null) {
    score += name.toLowerCase().contains('universal') ? 25 : 10;
  } else {
    // 32-bit builds still run on the matching 64-bit system.
    final runs = (arch == 'x64' && assetArch == 'x86') || (arch == 'arm64' && assetArch == 'armv7');
    score += runs ? 2 : -60;
  }
  if (assetOs == null) score -= 9;
  final ext = extensionOf(name);
  const preferred = {
    TargetOs.windows: ['.exe', '.msi', '.zip'],
    TargetOs.android: ['.apk'],
    TargetOs.linux: ['.appimage', '.deb', '.rpm', '.tar.gz'],
    TargetOs.macos: ['.dmg', '.pkg', '.zip'],
  };
  final rank = preferred[os]!.indexOf(ext);
  if (rank >= 0) score += 10 - rank * 2;
  if (name.toLowerCase().contains('debug')) score -= 15;
  return score;
}

/// Best fit first; ties keep the order the project published them in.
List<ReleaseAsset> sortForDevice(List<ReleaseAsset> assets, TargetOs os, String arch) {
  final indexed = assets.indexed.toList()
    ..sort((a, b) {
      final c = suitability(b.$2.name, os, arch).compareTo(suitability(a.$2.name, os, arch));
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
  return [for (final e in indexed) e.$2];
}
