import 'dart:async';
import 'dart:io';
import 'dart:math';

import '../monitor/model.dart';
import 'codec.dart';

const receiverNs = 'urn:x-cast:com.google.cast.receiver';
const connectionNs = 'urn:x-cast:com.google.cast.tp.connection';
const heartbeatNs = 'urn:x-cast:com.google.cast.tp.heartbeat';
const mdxNs = 'urn:x-cast:com.google.youtube.mdx';
const _receiver = 'receiver-0';
const _timeout = Duration(seconds: 10);

class SessionChanged implements Exception {}

class MissingMdx implements Exception {}

abstract interface class CastLink {
  Future<void> watch(
    String ip,
    void Function(Phase) phase,
    void Function(String) ready, {
    void Function(CastVolume?)? onVolume,
  });
  bool setVolume({double? level, bool? muted});
  void close();
}

abstract interface class CastWire {
  Future<Stream<CastMessage>> open(String ip);
  void send(CastMessage message);
  void close();
}

class TlsWire implements CastWire {
  ConnectionTask<SecureSocket>? _connecting;
  SecureSocket? _secure;
  bool _closed = false;

  @override
  Future<Stream<CastMessage>> open(String ip) async {
    if (!Settings.validIp(ip) || _closed) throw const SocketException('LAN');
    // A Cast receiver presents a self-signed certificate. Restrict the
    // exception to this connection to the validated literal LAN address.
    // SecureSocket.secure would detach its input Socket before validation.
    final task = _connecting = await SecureSocket.startConnect(
      InternetAddress(ip),
      8009,
      onBadCertificate: (_) => !_closed,
    );
    if (_closed) task.cancel();
    final tls = _secure = await task.socket;
    _connecting = null;
    if (_closed || tls.remoteAddress.address != ip || tls.remotePort != 8009) {
      tls.destroy();
      throw const SocketException('LAN');
    }
    return CastMessage.frames(tls);
  }

  @override
  void send(CastMessage message) => _secure?.add(message.encode());

  @override
  void close() {
    _closed = true;
    _connecting?.cancel();
    _secure?.destroy();
  }
}

/// One Cast connection per attempt. Never launches or stops an application.
class Receiver implements CastLink {
  Receiver({CastWire? wire}) : _wire = wire ?? TlsWire();
  final CastWire _wire;
  final sender = 'sender-${Random.secure().nextInt(1 << 30)}';
  final _done = Completer<void>();
  Timer? _heartbeat, _response, _mdxTimeout;
  StreamSubscription<CastMessage>? _messages;
  int _request = 0;
  String? _transport, _session, _screen;
  int _unanswered = 0;
  bool _receivedStatus = false;
  void Function(CastVolume?)? _onVolume;
  CastVolume? _volume;

  @override
  bool setVolume({double? level, bool? muted}) {
    if (_volume == null ||
        _screen == null ||
        _done.isCompleted ||
        (level == null) == (muted == null) ||
        (level != null && (!level.isFinite || level < 0 || level > 1))) {
      return false;
    }
    _send(_receiver, receiverNs, 'SET_VOLUME', {
      'requestId': ++_request,
      'volume': {'level': ?level, 'muted': ?muted},
    });
    return true;
  }

  void _reportVolume(Object? raw) {
    CastVolume? current;
    if (raw case {'level': final num level, 'muted': final bool muted}) {
      if (level.isFinite &&
          level >= 0 &&
          level <= 1 &&
          raw['controlType'] != 'fixed') {
        current = (level: level.toDouble(), muted: muted);
      }
    }
    if (_volume != current) {
      _volume = current;
      _onVolume?.call(current);
    }
  }

  late void Function(Phase) _phase;
  late void Function(String) _ready;

  @override
  Future<void> watch(
    String ip,
    void Function(Phase) phase,
    void Function(String) ready, {
    void Function(CastVolume?)? onVolume,
  }) async {
    _onVolume = onVolume;
    _phase = phase;
    _ready = ready;
    final stream = await _wire.open(ip).timeout(_timeout);
    if (_done.isCompleted) return;
    _messages = stream.listen(
      (message) {
        try {
          _handle(message);
        } catch (error) {
          _fail(error);
        }
      },
      onDone: () => _fail(const SocketException('Cast')),
      onError: _fail,
    );
    try {
      _connect(_receiver);
      _status();
      _heartbeat = Timer.periodic(const Duration(seconds: 8), (timer) {
        try {
          if (_unanswered >= 2) throw TimeoutException('PONG');
          _unanswered++;
          _send(_receiver, heartbeatNs, 'PING');
          if (_response == null) _status();
          if (_screen != null && _mdxTimeout == null && timer.tick % 3 == 0) {
            _askMdx();
          }
        } catch (error) {
          _fail(error);
        }
      });
    } catch (error) {
      _fail(error);
    }
    return _done.future;
  }

  void _fail(Object error) {
    if (!_done.isCompleted) _done.completeError(error);
  }

  void _send(
    String destination,
    String ns,
    String type, [
    Map<String, Object> fields = const {},
  ]) {
    if (!_done.isCompleted) {
      _wire.send(
        CastMessage(sender, destination, ns, {'type': type, ...fields}),
      );
    }
  }

  void _connect(String id) =>
      _send(id, connectionNs, 'CONNECT', {'origin': <String, Object>{}});
  // During an established session tolerate one late maintenance reply.
  // Initial discovery, explicit CLOSE and changed identity still fail fast.
  void _status({bool retry = false}) {
    _response = Timer(_timeout, () {
      if (_done.isCompleted) return;
      if (!_receivedStatus || retry) {
        return _fail(TimeoutException('GET_STATUS'));
      }
      try {
        _status(retry: true);
      } catch (error) {
        _fail(error);
      }
    });
    _send(_receiver, receiverNs, 'GET_STATUS', {'requestId': ++_request});
  }

  void _askMdx({bool retry = false}) {
    _mdxTimeout = Timer(_timeout, () {
      if (_done.isCompleted) return;
      if (_screen == null || retry) return _fail(TimeoutException('MDX'));
      try {
        _askMdx(retry: true);
      } catch (error) {
        _fail(error);
      }
    });
    _send(_transport!, mdxNs, 'getMdxSessionStatus', {'requestId': ++_request});
  }

  void _handle(CastMessage message) {
    if (_done.isCompleted ||
        (message.destination != sender && message.destination != '*')) {
      return;
    }
    final source = message.source;
    if (source != _receiver && source != _transport) return;
    final payload = message.payload;
    final type = payload['type'];
    if (message.namespace == heartbeatNs) {
      if (type == 'PING') _send(source, heartbeatNs, 'PONG');
      if (source == _receiver && (type == 'PONG' || type == 'PING')) {
        _unanswered = 0;
      }
    } else if (message.namespace == connectionNs && type == 'CLOSE') {
      throw const SocketException('CLOSE');
    } else if (message.namespace == receiverNs &&
        source == _receiver &&
        type == 'RECEIVER_STATUS') {
      final status = payload['status'];
      if (status is! Map) throw const FormatException('Cast-status');
      _unanswered = 0;
      _receivedStatus = true;
      _reportVolume(status['volume']);
      _response?.cancel();
      _response = null;
      final apps = status['applications'] ?? [];
      if (apps is! List) throw const FormatException('Cast-apps');
      final app = apps
          .whereType<Map>()
          .where(
            (entry) =>
                entry['appId'] == '233637DE' ||
                entry['universalAppId'] == '233637DE',
          )
          .firstOrNull;
      if (app == null) {
        if (_transport != null) throw SessionChanged();
        _phase(Phase.waiting);
        return;
      }
      final ns = app['namespaces'];
      if (ns != null &&
          (ns is! List ||
              !ns.whereType<Map>().any((e) => e['name'] == mdxNs))) {
        throw MissingMdx();
      }
      final target = app['transportId'];
      final session = app['sessionId'];
      if (target is! String ||
          target.isEmpty ||
          target == _receiver ||
          (session != null && session is! String)) {
        throw const FormatException('Cast-transport');
      }
      if (_transport != null) {
        if (target != _transport || session != _session) throw SessionChanged();
        return;
      }
      _transport = target;
      _session = session as String?;
      _phase(Phase.mdx);
      _connect(target);
      _askMdx();
    } else if (message.namespace == mdxNs &&
        source == _transport &&
        type == 'mdxSessionStatus') {
      final data = payload['data'];
      final id = data is Map ? data['screenId'] : null;
      if (id is! String || id.trim().isEmpty || id.length > 512) {
        throw MissingMdx();
      }
      _mdxTimeout?.cancel();
      _mdxTimeout = null;
      if (_screen == null) {
        _screen = id;
        _ready(id);
      } else if (id != _screen) {
        throw SessionChanged();
      }
    }
  }

  @override
  void close() {
    _heartbeat?.cancel();
    _response?.cancel();
    _mdxTimeout?.cancel();
    unawaited(_messages?.cancel());
    _wire.close();
    if (!_done.isCompleted) _done.complete();
  }
}
