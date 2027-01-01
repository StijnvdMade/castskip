import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'events.dart';
import 'command.dart';

class LoungeHttp implements Exception {
  LoungeHttp(this.status);
  final int status;
}

abstract interface class Transport {
  Future<String> post(
    Uri uri,
    Map<String, String> headers,
    String body,
    Duration timeout,
  );
  void close();
}

class Https implements Transport {
  // Never cancel an in-flight command when just the RPC stream times out.
  HttpClient? _commands, _events;
  static HttpClient _client() =>
      HttpClient()..connectionTimeout = const Duration(seconds: 10);

  @override
  Future<String> post(
    Uri uri,
    Map<String, String> headers,
    String body,
    Duration timeout,
  ) {
    final poll = uri.queryParameters['RID'] == 'rpc';
    final client = poll ? (_events ??= _client()) : (_commands ??= _client());
    Future<String> request() async {
      final req = await client.postUrl(uri);
      req.followRedirects = false;
      headers.forEach(req.headers.set);
      req.add(utf8.encode(body));
      final response = await req.close();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw LoungeHttp(response.statusCode);
      }
      final bytes = <int>[];
      await for (final chunk in response) {
        if (bytes.length + chunk.length > 2 * 1024 * 1024) {
          throw const FormatException('Lounge-omvang');
        }
        bytes.addAll(chunk);
      }
      return utf8.decode(bytes);
    }

    return request().timeout(
      timeout,
      onTimeout: () {
        client.close(force: true);
        if (poll) {
          _events = null;
        } else {
          _commands = null;
        }
        throw TimeoutException('Lounge');
      },
    );
  }

  @override
  void close() {
    _events?.close(force: true);
    _events = null;
    _commands?.close(force: true);
    _commands = null;
  }
}

abstract interface class LoungeLink {
  Future<List<PlaybackUpdate>> bind(String screen);
  Future<List<PlaybackUpdate>> poll();
  Future<void> send(LoungeCommand command);
  void close();
}

String newClientId() {
  final random = Random.secure();
  return base64Url.encode(List.generate(18, (_) => random.nextInt(256)));
}

/// Single-use bind. A reconnect always creates a fresh transport, credentials,
/// command counters and ACK. Only the RPC poll may overlap one command.
class Lounge implements LoungeLink {
  Lounge(String clientId, {Transport? transport})
    : _http = transport ?? Https(),
      _identity = {
        'device': 'REMOTE_CONTROL',
        'id': clientId,
        'name': 'CastSkip',
        'mdx-version': '3',
        'pairing_type': 'cast',
        'app': 'android-phone-13.14.55',
      };
  final Transport _http;
  final Map<String, String> _identity;
  final _cursor = EventCursor();
  static const _bind = 'bc/bind';
  static const _version = {'VER': '8', 'CVER': '1'};
  String? _token, _sid, _gsession;
  bool _closed = false, _started = false, _busy = false, _polling = false;
  int _rid = 1, _offset = 0;

  Future<String> _post(
    String path,
    Map<String, String> query,
    Map<String, String> body, {
    int seconds = 10,
  }) async {
    if (_closed) throw LoungeEnded();
    final result = await _http.post(
      Uri.https('www.youtube.com', '/api/lounge/$path', query),
      {
        'Origin': 'https://www.youtube.com/',
        'Content-Type': 'application/x-www-form-urlencoded',
        'X-YouTube-LoungeId-Token': ?_token,
      },
      Uri(queryParameters: body).query,
      Duration(seconds: seconds),
    );
    if (_closed) throw LoungeEnded();
    return result;
  }

  static String _required(Object? data) {
    if (data is! String ||
        data.trim().isEmpty ||
        data.contains(RegExp(r'[\r\n]'))) {
      throw const FormatException('Lounge-sessie');
    }
    return data;
  }

  @override
  Future<List<PlaybackUpdate>> bind(String screen) async {
    if (_started) throw StateError('Lounge-bind');
    _started = true;
    final result = jsonDecode(
      await _post('pairing/get_lounge_token_batch', {}, {'screen_ids': screen}),
    );
    if (result case {'screens': [{'loungeToken': final token}, ...]}) {
      _token = _required(token);
    } else {
      throw const FormatException('Lounge-token');
    }
    final batch = parseEvents(
      await _post(_bind, {..._version, 'RID': '0'}, _identity),
    );
    _sid = _required(batch.where((e) => e.name == 'c').firstOrNull?.data);
    _gsession = _required(batch.where((e) => e.name == 'S').firstOrNull?.data);
    return _cursor.accept(batch);
  }

  Map<String, String> get _session {
    if (_closed || _sid == null || _gsession == null) throw LoungeEnded();
    return {'SID': _sid!, 'gsessionid': _gsession!};
  }

  @override
  Future<List<PlaybackUpdate>> poll() async {
    if (_polling) throw StateError('Parallelle poll');
    _polling = true;
    try {
      final batch = parseEvents(
        await _post(
          _bind,
          {
            ..._session,
            ..._identity,
            'loungeIdToken': _token!,
            'VER': '8',
            'v': '2',
            'RID': 'rpc',
            'TYPE': 'xmlhttp',
            't': '1',
            'AID': '${_cursor.ack}',
            'CI': '1',
          },
          {},
          seconds: 45,
        ),
      );
      for (final e in batch) {
        if (e.index <= _cursor.ack) continue;
        if ((e.name == 'c' && e.data != _sid) ||
            (e.name == 'S' && e.data != _gsession)) {
          throw LoungeEnded();
        }
      }
      return _cursor.accept(batch);
    } finally {
      _polling = false;
    }
  }

  @override
  Future<void> send(LoungeCommand command) async {
    if (_busy) throw StateError('Parallelle opdracht');
    _busy = true;
    try {
      // Reserve before I/O. A timeout does not mean the receiver did nothing.
      final session = _session;
      final rid = _rid++;
      final offset = _offset++;
      await _post(_bind, {
        ...session,
        ..._version,
        'RID': '$rid',
      }, command.body(offset));
    } finally {
      _busy = false;
    }
  }

  @override
  void close() {
    _closed = true;
    _sid = _token = _gsession = null;
    _http.close();
  }
}
