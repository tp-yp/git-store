/// The user in `@name` or in a link to a profile, or null for anything else.
String? parseUserLink(String input) => RegExp(
  r'^(?:@|(?:https?://)?(?:www\.)?github\.com/(?:@|orgs/)?)([A-Za-z0-9](?:[A-Za-z0-9-_]{0,38}))/?(?:\?.*)?$',
  caseSensitive: false,
).firstMatch(input.trim())?[1];

/// Accepts whatever a person is likely to paste: a repository page, a deep
/// link inside it, an SSH address, or just `owner/name`.
({String owner, String name})? parseRepoLink(String input) {
  var s = input.trim();
  if (s.isEmpty) return null;
  final ssh = RegExp(r'^(?:ssh://)?git@github\.com[:/](.+)$', caseSensitive: false).firstMatch(s);
  if (ssh != null) {
    s = ssh[1]!;
  } else {
    final web = RegExp(r'^(?:https?://)?(?:www\.)?github\.com/(.+)$', caseSensitive: false).firstMatch(s);
    final api = RegExp(r'^https?://api\.github\.com/repos/(.+)$', caseSensitive: false).firstMatch(s);
    if (web != null) {
      s = web[1]!;
    } else if (api != null) {
      s = api[1]!;
    } else if (s.contains('://') || s.split('/').length != 2) {
      return null;
    }
  }
  final parts = s.split(RegExp(r'[?#]')).first.split('/').where((p) => p.isNotEmpty).toList();
  if (parts.length < 2) return null;
  final owner = parts[0];
  final name = parts[1].replaceFirst(RegExp(r'\.git$'), '');
  final ownerOk = RegExp(r'^[A-Za-z0-9](?:[A-Za-z0-9-_]{0,38})$').hasMatch(owner);
  final nameOk = RegExp(r'^[A-Za-z0-9._-]{1,100}$').hasMatch(name) && name != '.' && name != '..';
  return ownerOk && nameOk ? (owner: owner, name: name) : null;
}
