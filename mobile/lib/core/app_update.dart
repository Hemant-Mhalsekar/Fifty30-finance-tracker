import 'dart:convert';

import 'package:http/http.dart' as http;

/// This app's version, stamped in by the release build from its tag (`app-v0.8.2` → 0.8.2).
/// Empty in a local build (`flutter run`), which never asks about updates.
const String appVersion = String.fromEnvironment('APP_VERSION');

/// Where releases are published (GitHub Releases, the README's "Download the app").
const String releasesPage = 'https://github.com/Hemant-Mhalsekar/Fifty30-finance-tracker/releases/latest';
const String _latestApi = 'https://api.github.com/repos/Hemant-Mhalsekar/Fifty30-finance-tracker/releases/latest';

/// A newer release than this app: its version, what changed, and where to get the APK.
class AppUpdate {
  const AppUpdate({required this.version, required this.notes, required this.downloadUrl});

  final String version;

  /// The release's notes, as written on GitHub (may be empty).
  final String notes;

  /// The APK itself when the release has one, otherwise the release page.
  final String downloadUrl;
}

/// -1, 0 or 1 as [a] is older than, the same as or newer than [b] ("0.8.10" is newer than "0.8.9").
int compareVersions(String a, String b) {
  List<int> parts(String v) => [
        for (final p in v.trim().replaceFirst(RegExp(r'^app-v|^v'), '').split(RegExp(r'[.+-]')).take(3))
          int.tryParse(p) ?? 0,
      ];
  final x = parts(a);
  final y = parts(b);
  for (var i = 0; i < 3; i++) {
    final l = i < x.length ? x[i] : 0;
    final r = i < y.length ? y[i] : 0;
    if (l != r) return l < r ? -1 : 1;
  }
  return 0;
}

/// Reads GitHub's answer for the latest release; an update only if it's newer than [current].
AppUpdate? updateFrom(Map<String, dynamic> release, String current) {
  final tag = release['tag_name'] as String? ?? '';
  if (!tag.startsWith('app-v') || release['draft'] == true || release['prerelease'] == true) return null;
  final version = tag.substring('app-v'.length);
  if (current.isEmpty || compareVersions(version, current) <= 0) return null;
  String? apk;
  for (final asset in release['assets'] as List<dynamic>? ?? const []) {
    final url = (asset as Map<String, dynamic>)['browser_download_url'] as String?;
    if (url != null && url.startsWith('https://') && url.endsWith('.apk')) apk = url;
  }
  final page = release['html_url'] as String?;
  return AppUpdate(
    version: version,
    notes: (release['body'] as String? ?? '').trim(),
    downloadUrl: apk ?? (page != null && page.startsWith('https://') ? page : releasesPage),
  );
}

/// Asks GitHub for the latest release. Null when there's nothing newer, in a local build, or when
/// GitHub can't be reached (it's tried again another day).
Future<AppUpdate?> checkForUpdate({http.Client? client}) async {
  if (appVersion.isEmpty) return null;
  final c = client ?? http.Client();
  try {
    final response = await c
        .get(Uri.parse(_latestApi), headers: {'Accept': 'application/vnd.github+json'})
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) return null;
    return updateFrom(jsonDecode(response.body) as Map<String, dynamic>, appVersion);
  } on Object {
    return null;
  } finally {
    if (client == null) c.close();
  }
}
