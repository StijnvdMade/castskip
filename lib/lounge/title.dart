import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'events.dart';

abstract interface class TitleSource {
  Future<String?> fetch(String video);
  void close();
}

/// Only used for a visible player without embedded metadata. A missing or
/// private video must never take down the Lounge connection.
class YouTubeTitle implements TitleSource {
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 4);

  @override
  Future<String?> fetch(String video) async {
    if (!validVideoId(video)) return null;
    try {
      return await _read(video).timeout(const Duration(seconds: 6));
    } finally {
      close();
    }
  }

  Future<String?> _read(String video) async {
    final uri = Uri.https('www.youtube.com', '/oembed', {
      'url': 'https://www.youtube.com/watch?v=$video',
      'format': 'json',
    });
    final request = await _client.getUrl(uri);
    request.followRedirects = false;
    final response = await request.close();
    if (response.statusCode != 200) return null;
    final bytes = <int>[];
    await for (final chunk in response) {
      if (bytes.length + chunk.length > 65536) return null;
      bytes.addAll(chunk);
    }
    final data = jsonDecode(utf8.decode(bytes));
    return data is Map ? cleanTitle(data['title']) : null;
  }

  @override
  void close() => _client.close(force: true);
}
