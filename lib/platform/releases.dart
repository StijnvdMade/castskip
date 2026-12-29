import 'dart:async';
import 'dart:convert';
import 'dart:io';

typedef Release = ({
  int build,
  String version,
  String tag,
  String filename,
  bool test,
});

/// The standard latest endpoint omits pre-releases. Only consider builds that
/// have an uploaded ARM64 APK from this project's workflow.
class Releases {
  static final _apk = RegExp(
    r'^CastSkip-(\d+\.\d+\.\d+)-(\d+)-(release|test)-arm64-[0-9a-f]{8}\.apk$',
  );
  // Local builds can have a lower Android build number than older CI builds.
  static bool newer(Release? item, String version, int build) {
    if (item == null || item.build <= build) return false;
    final installed = version.split('.').map(int.tryParse).toList();
    if (installed.length != 3 || installed.contains(null)) return false;
    final candidate = item.version.split('.').map(int.tryParse).toList();
    for (var i = 0; i < 3; i++) {
      if (candidate[i] == null) return false;
      if (candidate[i] != installed[i]) return candidate[i]! > installed[i]!;
    }
    return true;
  }

  static Release? parse(String body) {
    final releases = jsonDecode(body);
    if (releases is! List) throw const FormatException('GitHub');
    Release? best;
    for (final item in releases.whereType<Map>()) {
      if (item['draft'] != false || item['assets'] is! List) continue;
      for (final asset in (item['assets'] as List).whereType<Map>()) {
        if (asset['state'] != 'uploaded') continue;
        final match = _apk.firstMatch('${asset['name']}');
        if (match == null) continue;
        final version = match[1]!;
        final build = int.tryParse(match[2]!);
        if (build == null || build < 1 || build > 2100000000) continue;
        final tag = item['tag_name'];
        if (tag != 'v$version-build.$build' && tag != 'v$version') continue;
        if (best == null || build > best.build) {
          best = (
            version: version,
            build: build,
            tag: tag as String,
            filename: match[0]!,
            test: match[3] == 'test',
          );
        }
      }
    }
    return best;
  }

  static String? cache(Release? item) => item == null
      ? null
      : jsonEncode([
          {
            'tag_name': item.tag,
            'draft': false,
            'assets': [
              {'state': 'uploaded', 'name': item.filename},
            ],
          },
        ]);

  static Future<Release?> fetch() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      return await _read(client).timeout(const Duration(seconds: 10));
    } finally {
      client.close(force: true);
    }
  }

  static Future<Release?> _read(HttpClient client) async {
    final request = await client.getUrl(
      Uri.https('api.github.com', '/repos/StijnvdMade/castskip/releases', {
        'per_page': '20',
      }),
    );
    request.followRedirects = false;
    request.headers.set('User-Agent', 'CastSkip-Android');
    request.headers.set('Accept', 'application/vnd.github+json');
    final response = await request.close();
    if (response.statusCode != 200) throw const HttpException('GitHub');
    final bytes = <int>[];
    await for (final chunk in response) {
      if (bytes.length + chunk.length > 1024 * 1024) {
        throw const FormatException('GitHub');
      }
      bytes.addAll(chunk);
    }
    return parse(utf8.decode(bytes));
  }
}
