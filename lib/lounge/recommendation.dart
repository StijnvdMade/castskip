import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'events.dart';

abstract interface class RecommendationSource {
  Future<String?> fetch(String video);
  void close();
}

/// Read only YouTube's explicit autoplay selection. No sign-in, scripts,
/// cookies from the Lounge session or arbitrary links from the results list.
class YouTubeRecommendation implements RecommendationSource {
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
  static const _limit = 4 * 1024 * 1024;

  @override
  Future<String?> fetch(String video) async {
    if (!validVideoId(video)) return null;
    try {
      return await _read(video).timeout(const Duration(seconds: 8));
    } finally {
      close();
    }
  }

  Future<String?> _read(String video) async {
    final request = await _client.getUrl(
      Uri.https('www.youtube.com', '/watch', {'v': video}),
    );
    request.followRedirects = false;
    request.headers.set(HttpHeaders.acceptHeader, 'text/html');
    final response = await request.close();
    if (response.statusCode != 200 ||
        response.headers.contentType?.mimeType != 'text/html') {
      return null;
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (bytes.length + chunk.length > _limit) return null;
      bytes.add(chunk);
    }
    return parse(utf8.decode(bytes.takeBytes()), video);
  }

  static final _initial = RegExp(
    r'''(?:var\s+ytInitialData|window\[["']ytInitialData["']\])\s*=\s*''',
  );

  static String? parse(String page, String video) {
    if (!validVideoId(video) || page.length > _limit) return null;
    final start = _initial.firstMatch(page)?.end;
    if (start == null) return null;
    final end = page.indexOf('</script>', start);
    if (end < 0) return null;
    final data = page.substring(start, end).trimRight();
    Object? root;
    try {
      root = jsonDecode(
        data.endsWith(';') ? data.substring(0, data.length - 1) : data,
      );
    } on FormatException {
      return null;
    }
    if (root is! Map) return null;
    final current = root['currentVideoEndpoint'];
    if (current != null) {
      if (current case {'watchEndpoint': {'videoId': final String id}}) {
        if (id != video) return null;
      } else {
        return null;
      }
    } else if (!page.contains(
      'rel="canonical" href="https://www.youtube.com/watch?v=$video"',
    )) {
      return null;
    }

    String? candidate;
    if (root['contents'] case {
      'twoColumnWatchNextResults': {
        'autoplay': {
          'autoplay': {
            'sets': [
              {
                'autoplayVideo': {
                  'watchEndpoint': {'videoId': final String id},
                },
              },
              ...,
            ],
          },
        },
      },
    }) {
      candidate = id;
    } else if (root['playerOverlays'] case {
      'playerOverlayRenderer': {
        'autoplay': {
          'playerOverlayAutoplayRenderer': {'videoId': final String id},
        },
      },
    }) {
      candidate = id;
    }
    return validVideoId(candidate) && candidate != video ? candidate : null;
  }

  @override
  void close() => _client.close(force: true);
}
