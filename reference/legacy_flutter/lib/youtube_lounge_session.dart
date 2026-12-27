import 'dart:convert';
import 'dart:async';

import 'package:http/http.dart' as http;

class LoungeHttpException implements Exception {
  LoungeHttpException(this.statusCode);

  final int statusCode;

  @override
  String toString() => 'LoungeHttpException($statusCode)';
}

class LoungePollResult {
  const LoungePollResult({
    required this.ack,
    required this.skipAvailable,
    this.adState,
    this.isSkippable,
    this.skipTime,
  });

  final int ack;
  final bool skipAvailable;
  final Object? adState;
  final Object? isSkippable;
  final Object? skipTime;
}

/// Minimal Dart port of the casttube YouTube Lounge session used by the
/// working Python PoC. It only implements what CastSkip needs:
/// - obtain Lounge token from a Chromecast YouTube screenId
/// - bind to the current session
/// - long-poll events
/// - send __sc=skipAd
class YouTubeLoungeSession {
  YouTubeLoungeSession({
    required this.screenId,
    this.connectTimeout = const Duration(seconds: 10),
    http.Client? client,
  }) : _client = client ?? http.Client();

  static const _youtubeBase = 'https://www.youtube.com/';
  static const _bindUrl = '${_youtubeBase}api/lounge/bc/bind';
  static const _loungeTokenUrl =
      '${_youtubeBase}api/lounge/pairing/get_lounge_token_batch';

  static const _headers = <String, String>{
    'Origin': _youtubeBase,
    'Content-Type': 'application/x-www-form-urlencoded',
  };

  static const _loungeHeader = 'X-YouTube-LoungeId-Token';

  static const _bindData = <String, String>{
    'device': 'REMOTE_CONTROL',
    'id': 'aaaaaaaaaaaaaaaaaaaaaaaaaa',
    'name': 'CastSkip',
    'mdx-version': '3',
    'pairing_type': 'cast',
    'app': 'android-phone-13.14.55',
  };

  final String screenId;
  final Duration connectTimeout;
  final http.Client _client;

  String? _loungeToken;
  String? _sid;
  String? _gsessionId;
  int _rid = 0;
  int _requestCount = 0;

  bool get isBound =>
      _loungeToken != null && _sid != null && _gsessionId != null;

  Future<void> start() async {
    await _getLoungeToken();
    await _bind();
  }

  Future<void> _getLoungeToken() async {
    final response = await _client
        .post(
          Uri.parse(_loungeTokenUrl),
          headers: _headers,
          body: <String, String>{'screen_ids': screenId},
        )
        .timeout(connectTimeout);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw LoungeHttpException(response.statusCode);
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final screens = decoded['screens'];
    if (screens is! List || screens.isEmpty || screens.first is! Map) {
      throw StateError('YouTube returned no Lounge screen token.');
    }

    final screen = Map<String, dynamic>.from(screens.first as Map);
    final token = screen['loungeToken'];
    if (token is! String || token.isEmpty) {
      throw StateError('YouTube returned an empty Lounge token.');
    }

    _loungeToken = token;
  }

  Future<void> _bind() async {
    final token = _requireToken();
    _rid = 0;
    _requestCount = 0;

    final uri = _withQuery(_bindUrl, <String, String>{
      'RID': '$_rid',
      'VER': '8',
      'CVER': '1',
    });

    final response = await _client
        .post(
          uri,
          headers: <String, String>{
            ..._headers,
            _loungeHeader: token,
          },
          body: _bindData,
        )
        .timeout(connectTimeout);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw LoungeHttpException(response.statusCode);
    }

    final sidMatch = RegExp(r'"c","(.*?)","').firstMatch(response.body);
    final gsessionMatch = RegExp(r'"S","(.*?)"\]').firstMatch(response.body);

    if (sidMatch == null || gsessionMatch == null) {
      throw StateError('Could not extract SID/gsessionid from Lounge bind.');
    }

    _sid = sidMatch.group(1);
    _gsessionId = gsessionMatch.group(1);
    _rid++;
  }

  Future<LoungePollResult> pollEvents(int ack) async {
    if (!isBound) {
      await start();
    }

    final token = _requireToken();
    final sid = _requireSid();
    final gsessionId = _requireGSessionId();

    final params = <String, String>{
      'loungeIdToken': token,
      'VER': '8',
      'v': '2',
      'RID': 'rpc',
      'SID': sid,
      'gsessionid': gsessionId,
      'TYPE': 'xmlhttp',
      't': '1',
      'AID': '$ack',
      'CI': '1',
      ..._bindData,
    };

    final response = await _client
        .post(
          _withQuery(_bindUrl, params),
          headers: <String, String>{
            ..._headers,
            _loungeHeader: token,
          },
        )
        .timeout(const Duration(seconds: 45));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (response.statusCode == 400 || response.statusCode == 404) {
        await _bind();
      }
      throw LoungeHttpException(response.statusCode);
    }

    var nextAck = ack;
    var skipAvailable = false;
    Object? adState;
    Object? isSkippable;
    Object? skipTime;

    for (final item in _parseEvents(response.body)) {
      if (item.length != 2 || item[0] is! num || item[1] is! List) {
        continue;
      }

      final index = (item[0] as num).toInt();
      if (index <= nextAck) {
        continue;
      }
      nextAck = index;

      final event = item[1] as List<dynamic>;
      if (event.length < 2 || event.first != 'onAdStateChange') {
        continue;
      }

      if (event[1] is! Map) {
        continue;
      }

      final data = Map<String, dynamic>.from(event[1] as Map);
      final value = data['isSkipEnabled'];
      skipAvailable = value == true ||
          (value is String && value.toLowerCase() == 'true');
      adState = data['adState'];
      isSkippable = data['isSkippable'];
      skipTime = data['skipTime'];
    }

    return LoungePollResult(
      ack: nextAck,
      skipAvailable: skipAvailable,
      adState: adState,
      isSkippable: isSkippable,
      skipTime: skipTime,
    );
  }

  Future<void> sendSkip() async {
    if (!isBound) {
      await start();
    }

    final token = _requireToken();
    final params = <String, String>{
      'SID': _requireSid(),
      'gsessionid': _requireGSessionId(),
      'RID': '$_rid',
      'VER': '8',
      'CVER': '1',
    };

    // casttube prefixes underscore-starting session keys with req{N}.
    final body = <String, String>{
      'req${_requestCount}__sc': 'skipAd',
      'count': '1',
    };

    final response = await _client
        .post(
          _withQuery(_bindUrl, params),
          headers: <String, String>{
            ..._headers,
            _loungeHeader: token,
          },
          body: body,
        )
        .timeout(connectTimeout);

    if (response.statusCode == 400 || response.statusCode == 404) {
      await _bind();
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw LoungeHttpException(response.statusCode);
    }

    _requestCount++;
    _rid++;
  }

  Uri _withQuery(String url, Map<String, String> query) {
    return Uri.parse(url).replace(queryParameters: query);
  }

  String _requireToken() =>
      _loungeToken ?? (throw StateError('Lounge token not initialized.'));

  String _requireSid() =>
      _sid ?? (throw StateError('Lounge SID not initialized.'));

  String _requireGSessionId() => _gsessionId ??
      (throw StateError('Lounge gsessionid not initialized.'));

  /// Parses the Lounge response format used by the Python PoC. Responses may
  /// contain decimal length-prefix lines followed by one or more JSON arrays.
  /// We do not trust character counts here; instead we scan complete JSON arrays
  /// while respecting quoted strings and escapes.
  Iterable<List<dynamic>> _parseEvents(String text) sync* {
    var cursor = 0;

    while (cursor < text.length) {
      while (cursor < text.length &&
          (text[cursor] == '\n' ||
              text[cursor] == '\r' ||
              text[cursor] == ' ' ||
              text[cursor] == '\t')) {
        cursor++;
      }

      if (cursor >= text.length) {
        return;
      }

      if (text[cursor] != '[') {
        final newline = text.indexOf('\n', cursor);
        if (newline == -1) {
          return;
        }
        final prefix = text.substring(cursor, newline).trim();
        if (int.tryParse(prefix) == null) {
          throw const FormatException('Unexpected YouTube Lounge framing.');
        }
        cursor = newline + 1;
        continue;
      }

      final end = _findJsonArrayEnd(text, cursor);
      if (end == null) {
        throw const FormatException('Incomplete YouTube Lounge JSON frame.');
      }

      final decoded = jsonDecode(text.substring(cursor, end + 1));
      if (decoded is! List) {
        throw const FormatException('Unexpected Lounge JSON frame.');
      }

      for (final raw in decoded) {
        if (raw is List) {
          yield List<dynamic>.from(raw);
        }
      }

      cursor = end + 1;
    }
  }

  int? _findJsonArrayEnd(String text, int start) {
    var depth = 0;
    var inString = false;
    var escaped = false;

    for (var i = start; i < text.length; i++) {
      final char = text[i];

      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (char == '\\') {
          escaped = true;
        } else if (char == '"') {
          inString = false;
        }
        continue;
      }

      if (char == '"') {
        inString = true;
      } else if (char == '[') {
        depth++;
      } else if (char == ']') {
        depth--;
        if (depth == 0) {
          return i;
        }
      }
    }

    return null;
  }

  void close() {
    _client.close();
  }
}
