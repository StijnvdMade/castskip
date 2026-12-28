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

class AdUpdate {
  const AdUpdate(this.enabled, this.description);
  final bool enabled;
  final String description;

  static String _safe(Object? value) {
    if (value is num || value is bool) return '$value';
    if (value is String &&
        (num.tryParse(value)?.isFinite == true ||
            ['true', 'false'].contains(value.toLowerCase()))) {
      return value;
    }
    return '–';
  }

  factory AdUpdate.read(Object? fields) {
    final map = fields is Map ? fields : const {};
    final value = map['isSkipEnabled'];
    final enabled =
        value == true || (value is String && value.toLowerCase() == 'true');
    final ended = [
      'ended',
      'end',
      'stopped',
      'inactive',
      'none',
    ].contains(map['adState']?.toString().toLowerCase());
    final description = ['isSkipEnabled', 'adState', 'isSkippable', 'skipTime']
        .where((k) => k == 'isSkipEnabled' || map.containsKey(k))
        .map((k) => '$k=${_safe(map[k])}')
        .join(' · ');
    return AdUpdate(enabled && !ended, description);
  }
}

/// One cursor per bind. An empty poll never issues a new offer.
class EventCursor {
  int ack = -1;

  List<AdUpdate> accept(List<Event> batch) {
    final updates = <AdUpdate>[];
    for (final e in batch) {
      if (e.index <= ack) continue;
      ack = e.index;
      switch (e.name) {
        case 'onAdStateChange':
          updates.add(AdUpdate.read(e.data));
        case 'onAdEnded':
        case 'onAdEnd':
        case 'nowPlaying':
        case 'onVideoChange':
          updates.add(const AdUpdate(false, 'Nieuwe afspeelstatus'));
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
