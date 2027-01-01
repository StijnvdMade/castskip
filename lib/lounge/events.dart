import 'dart:convert';

typedef Event = ({int index, String name, Object? data});

/// BrowserChannel can concatenate arrays or prefix them with a decimal
/// character count (including a trailing newline). Validate the whole reply
/// before letting a partial ad update escape.
List<Event> parseEvents(String input) {
  final result = <Event>[];
  var pos = 0;
  bool whitespace(int c) => c == 32 || c == 9 || c == 10 || c == 13;
  void skipSpace() {
    while (pos < input.length && whitespace(input.codeUnitAt(pos))) {
      pos++;
    }
  }

  Never invalid() => throw const FormatException('Ongeldig Lounge-frame');
  skipSpace();
  while (pos < input.length) {
    int? length;
    if (input[pos] != '[') {
      final lf = input.indexOf('\n', pos);
      if (lf < 0) invalid();
      final prefix = input.substring(pos, lf).trim();
      if (!RegExp(r'^[0-9]{1,8}$').hasMatch(prefix)) invalid();
      length = int.parse(prefix);
      pos = lf + 1;
    }
    final start = pos;
    skipSpace();
    if (pos >= input.length || input[pos] != '[') invalid();
    var quoted = false, escaped = false, depth = 0;
    do {
      if (pos >= input.length) invalid();
      final c = input.codeUnitAt(pos++);
      if (escaped) {
        escaped = false;
        continue;
      }
      if (quoted && c == 92) {
        escaped = true;
        continue;
      }
      if (c == 34) {
        quoted = !quoted;
        continue;
      }
      if (!quoted) {
        if (c == 91 || c == 123) depth++;
        if (c == 93 || c == 125) depth--;
        if (depth > 100) invalid();
      }
    } while (depth > 0);
    final raw = input.substring(start, pos);
    final end = pos;
    skipSpace();
    if (length != null) {
      final chars = end - start;
      final extra = pos - end;
      bool matches(int n) => length! >= n && length <= n + extra;
      if (!matches(chars) && !matches(utf8.encode(raw).length)) invalid();
    }
    final frame = jsonDecode(raw);
    if (frame is! List) invalid();
    for (final item in frame) {
      if (item is! List || item.length != 2) invalid();
      final index = item.first;
      final event = item.last;
      if (index is! int ||
          index < 0 ||
          event is! List ||
          event.isEmpty ||
          event.first is! String) {
        invalid();
      }
      result.add((
        index: index,
        name: event.first as String,
        data: event.length > 1 ? event[1] : null,
      ));
    }
  }
  return result;
}

sealed class PlaybackUpdate {
  const PlaybackUpdate();
}

enum AdPhase { active, paused, ended, unknown }

class AdUpdate extends PlaybackUpdate {
  const AdUpdate(
    this.enabled,
    this.description, {
    this.phase = AdPhase.unknown,
    this.contentId,
    this.incomplete = false,
    this.skippable = false,
  });
  final bool enabled;
  final String description;
  final AdPhase phase;
  final String? contentId;
  final bool incomplete, skippable;

  static String _safe(Object? value) {
    if (value is num || value is bool) return '$value';
    if (value is String &&
        value.length <= 12 &&
        (num.tryParse(value)?.isFinite == true ||
            ['true', 'false'].contains(value.toLowerCase()))) {
      return value;
    }
    return '–';
  }

  factory AdUpdate.read(Object? fields, {bool adPlaying = false}) {
    final map = fields is Map ? fields : const {};
    final state = map['adState']?.toString().toLowerCase();
    final explicit = _true(map['isSkipEnabled']);
    final phase = switch (state) {
      '-1' ||
      '0' ||
      '1082' ||
      'ended' ||
      'end' ||
      'stopped' ||
      'inactive' ||
      'none' => AdPhase.ended,
      '2' || 'paused' => AdPhase.paused,
      '1' || '1081' || 'playing' || 'active' => AdPhase.active,
      _ when adPlaying || explicit => AdPhase.active,
      _ => AdPhase.unknown,
    };
    final description = ['isSkipEnabled', 'adState', 'isSkippable', 'skipTime']
        .where((k) => k == 'isSkipEnabled' || map.containsKey(k))
        .map((k) => '$k=${_safe(map[k])}')
        .join(' · ');
    // adPlaying can identify the break, but only onAdStateChange grants a skip.
    return AdUpdate(
      !adPlaying && explicit && phase == AdPhase.active,
      description,
      phase: phase,
      contentId: map['contentVideoId']?.toString(),
      skippable: _true(map['isSkippable']),
      incomplete: state == null && !adPlaying && !explicit,
    );
  }
}

bool _true(Object? v) =>
    v == true || (v is String && v.toLowerCase() == 'true');

double? _number(Object? v) {
  final n = double.tryParse('$v');
  return n != null && n.isFinite && n >= 0 ? n : null;
}

bool validVideoId(String? value) =>
    value != null && RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(value);

String? cleanTitle(Object? raw) {
  if (raw is! String || raw.length > 1024) return null;
  final text = raw
      .replaceAll(RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]'), ' ')
      .trim();
  return text.isEmpty ? null : text;
}

String? _title(Map data) {
  final id = data['videoId'];
  if (id is! String || !validVideoId(id)) return null;
  final title = cleanTitle(data['title'] ?? data['videoTitle']);
  if (title != null) return title;
  Object? nested = data['videoData'];
  if (nested is String && nested.length <= 16384) {
    try {
      nested = jsonDecode(nested);
    } on FormatException {
      return null;
    }
  }
  if (nested is! Map) return null;
  final nestedId = nested['videoId'] ?? nested['video_id'];
  return nestedId == null || nestedId == id
      ? cleanTitle(nested['title'])
      : null;
}

enum QueueEvent { availability, suggestion, modified }

class QueueUpdate extends PlaybackUpdate {
  const QueueUpdate(this.kind, {this.hasNext, this.suggestion, this.owner});
  final QueueEvent kind;
  final bool? hasNext;
  final String? suggestion, owner;
  factory QueueUpdate.availability(Map data) {
    final raw = data['hasNext']?.toString().toLowerCase();
    return QueueUpdate(
      QueueEvent.availability,
      owner: data['videoId']?.toString(),
      hasNext: switch (raw) {
        'true' => true,
        'false' => false,
        _ => null,
      },
    );
  }
}

class VideoUpdate extends PlaybackUpdate {
  VideoUpdate(Map data, {required bool identified})
    : id = identified || data.containsKey('videoId')
          ? (data['videoId']?.toString() ?? '')
          : null,
      title = _title(data),
      listId = data['listId']?.toString(),
      index = int.tryParse('${data['currentIndex'] ?? data['index']}'),
      seconds = _number(data['currentTime'] ?? data['currentTimeSec']),
      duration = _number(data['duration']),
      state = int.tryParse('${data['state']}'),
      speed = _number(data['playbackSpeed'] ?? data['playbackRate']),
      restricted =
          _true(data['isLive']) ||
          _true(data['isLiveContent']) ||
          data['isSeekable']?.toString().toLowerCase() == 'false' ||
          data['canSeek']?.toString().toLowerCase() == 'false';
  final String? id, listId, title;
  final int? index, state;
  final double? seconds, duration, speed;
  final bool restricted;
}

class RateUpdate extends PlaybackUpdate {
  RateUpdate(Map data)
    : speed = _number(data['playbackSpeed'] ?? data['playbackRate']);
  final double? speed;
}

/// One cursor per bind. An empty poll never issues a new offer.
class EventCursor {
  int ack = -1;
  List<PlaybackUpdate> accept(List<Event> batch) {
    final updates = <PlaybackUpdate>[];
    for (final e in batch) {
      if (e.index <= ack) continue;
      ack = e.index;
      final data = e.data;
      final fields = data is Map ? data : const {};
      switch (e.name) {
        case 'adPlaying':
        case 'onAdStateChange':
          updates.add(AdUpdate.read(fields, adPlaying: e.name == 'adPlaying'));
        case 'onAdEnded':
        case 'onAdEnd':
          updates.add(
            const AdUpdate(false, 'Reclame afgelopen', phase: AdPhase.ended),
          );
        case 'onHasPreviousNextChanged':
          updates.add(QueueUpdate.availability(fields));
        case 'autoplayUpNext':
          updates.add(
            QueueUpdate(
              QueueEvent.suggestion,
              suggestion: fields['videoId']?.toString(),
              owner: fields['contentVideoId']?.toString(),
            ),
          );
        case 'playlistModified':
        case 'onPlaylistModified':
        case 'onPlaylistChange':
          updates.add(const QueueUpdate(QueueEvent.modified));
        case 'nowPlaying':
        case 'onVideoChange':
        case 'onStateChange':
          updates.add(
            // Partial nowPlaying reports may only carry a state or rate.
            VideoUpdate(fields, identified: e.name == 'onVideoChange'),
          );
          if (fields.containsKey('hasNext')) {
            updates.add(QueueUpdate.availability(fields));
          }
        case 'onPlaybackSpeedChanged':
        case 'onPlaybackRateChange':
          updates.add(RateUpdate(fields));
        case 'stop':
        case 'close':
        case 'loungeScreenDisconnected':
          throw LoungeEnded();
      }
    }
    return updates;
  }
}

class LoungeEnded implements Exception {}
