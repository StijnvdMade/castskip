import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../monitor/model.dart';

typedef Segment = ({double start, double end, SegmentCategory category});

abstract interface class SegmentSource {
  Future<List<Segment>> fetch(
    String video,
    double duration,
    Set<SegmentCategory> categories,
  );
  void close();
}

/// One lookup per current video and selection. No watch tracking or votes.
class SponsorBlock implements SegmentSource {
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 6);

  static Uri endpoint(String id, Set<SegmentCategory> categories) {
    final prefix = sha256.convert(utf8.encode(id)).toString().substring(0, 5);
    return Uri.https('sponsor.ajay.app', '/api/skipSegments/$prefix', {
      'categories': jsonEncode(categories.map((c) => c.key).toList()),
      'actionType': 'skip',
    });
  }

  @override
  Future<List<Segment>> fetch(
    String video,
    double duration,
    Set<SegmentCategory> categories,
  ) async {
    try {
      final body = await _read(endpoint(video, categories))
          .timeout(const Duration(seconds: 10));
      return parse(body, video, duration, categories);
    } finally {
      close();
    }
  }

  Future<String> _read(Uri uri) async {
    final request = await _client.getUrl(uri);
    request.followRedirects = false;
    final response = await request.close();
    if (response.statusCode == 404) return '[]';
    if (response.statusCode != 200) throw const HttpException('SponsorBlock');
    final bytes = <int>[];
    await for (final chunk in response) {
      if (bytes.length + chunk.length > 1024 * 1024) {
        throw const FormatException('SponsorBlock');
      }
      bytes.addAll(chunk);
    }
    return utf8.decode(bytes);
  }

  static List<Segment> parse(
    String body,
    String video,
    double duration,
    Set<SegmentCategory> categories,
  ) {
    final videos = jsonDecode(body);
    if (videos is! List) throw const FormatException('SponsorBlock');
    final result = <Segment>[];
    for (final entry in videos.whereType<Map>()) {
      if (entry['videoID'] != video) continue;
      final segments = entry['segments'];
      if (segments is! List) throw const FormatException('Segmenten');
      for (final item in segments.whereType<Map>()) {
        final category = categories
            .where((c) => c.key == item['category'])
            .firstOrNull;
        if (category == null || item['actionType'] != 'skip') continue;
        final recorded = item['videoDuration'];
        if (recorded is num &&
            recorded > 0 &&
            (recorded - duration).abs() > 2) {
          continue;
        }
        if (item['segment'] case [final num start, final num end]) {
          if (start.isFinite &&
              end.isFinite &&
              start >= 0 &&
              start < end &&
              end <= duration) {
            result.add((
              start: start.toDouble(),
              end: end.toDouble(),
              category: category,
            ));
          }
        }
      }
    }
    return result..sort((a, b) => a.start.compareTo(b.start));
  }

  @override
  void close() => _client.close(force: true);
}
