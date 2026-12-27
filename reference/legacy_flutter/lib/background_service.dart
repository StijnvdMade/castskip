import 'dart:async';
import 'dart:io';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'cast_youtube_service.dart';
import 'youtube_lounge_session.dart';

const defaultChromecastIp = '10.0.0.2';
const ipStorageKey = 'chromecast_ip';

@pragma('vm:entry-point')
void foregroundStartCallback() {
  FlutterForegroundTask.setTaskHandler(CastSkipTaskHandler());
}

class CastSkipTaskHandler extends TaskHandler {
  CastSkipMonitor? _monitor;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    final ip =
        await FlutterForegroundTask.getData<String>(key: ipStorageKey) ??
            defaultChromecastIp;
    _startMonitor(ip);
  }

  void _startMonitor(String ip) {
    unawaited(_monitor?.stop());
    final monitor = CastSkipMonitor(ip: ip, onStatus: _emitStatus);
    _monitor = monitor;
    unawaited(monitor.run());
  }

  void _emitStatus(Map<String, dynamic> data) {
    FlutterForegroundTask.sendDataToMain(data);

    final state = data['state']?.toString() ?? 'monitoring';
    final detail = data['message']?.toString() ?? '';
    FlutterForegroundTask.updateService(
      notificationTitle: 'CastSkip • $state',
      notificationText: detail.isEmpty ? 'Chromecast wordt gemonitord' : detail,
    );
  }

  @override
  void onReceiveData(Object data) {
    if (data is! Map) {
      return;
    }

    final map = Map<String, dynamic>.from(data);
    final command = map['command'];

    if (command == 'skipNow') {
      unawaited(_monitor?.skipNow());
    } else if (command == 'reconnect') {
      final ip = map['ip']?.toString().trim();
      if (ip != null && ip.isNotEmpty) {
        _startMonitor(ip);
      }
    }
  }

  @override
  void onNotificationButtonPressed(String id) {
    if (id == 'skip') {
      unawaited(_monitor?.skipNow());
    } else if (id == 'stop') {
      FlutterForegroundTask.stopService();
    }
  }

  @override
  void onRepeatEvent(DateTime timestamp) {
    // The monitor owns its own long-poll loop.
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    await _monitor?.stop();
    _monitor = null;
  }
}

class CastSkipMonitor {
  CastSkipMonitor({
    required this.ip,
    required this.onStatus,
  });

  final String ip;
  final void Function(Map<String, dynamic>) onStatus;

  YouTubeCastBridge? _castBridge;
  YouTubeLoungeSession? _lounge;
  bool _stopping = false;
  bool _skipInFlight = false;
  int _skipCount = 0;
  DateTime? _lastSkip;

  Future<void> run() async {
    var failures = 0;

    while (!_stopping) {
      try {
        _emit('connecting', 'Verbinden met Chromecast $ip…');

        final castBridge = YouTubeCastBridge(ip: ip);
        _castBridge = castBridge;
        final screenId = await castBridge.connectAndGetScreenId();

        if (_stopping) {
          break;
        }

        _emit('youtube', 'YouTube-sessie gevonden; Lounge koppelen…');

        final lounge = YouTubeLoungeSession(screenId: screenId);
        _lounge = lounge;
        await lounge.start();

        failures = 0;
        var ack = -1;
        _emit('monitoring', 'Verbonden • wacht op skippable advertentie');

        while (!_stopping) {
          try {
            final result = await lounge.pollEvents(ack);
            ack = result.ack;

            if (result.adState != null || result.isSkippable != null) {
              _emit(
                result.skipAvailable ? 'ad detected' : 'monitoring',
                result.skipAvailable
                    ? 'Skip beschikbaar • advertentie gedetecteerd'
                    : 'Ad-status: ${result.adState ?? 'niet skipbaar'}',
                extra: <String, dynamic>{
                  'skipAvailable': result.skipAvailable,
                  'adState': result.adState?.toString(),
                  'isSkippable': result.isSkippable?.toString(),
                  'skipTime': result.skipTime?.toString(),
                },
              );
            }

            if (result.skipAvailable && _cooldownPassed()) {
              await _sendSkip(auto: true);
            }

            await Future<void>.delayed(const Duration(milliseconds: 350));
          } on TimeoutException {
            // Long-poll timeouts are expected occasionally; continue without
            // destroying a healthy Cast session.
            _emit('monitoring', 'Geen events; statusverbinding vernieuwen…');
          } on LoungeHttpException catch (error) {
            throw StateError('Lounge HTTP ${error.statusCode}');
          }
        }
      } catch (error) {
        if (_stopping) {
          break;
        }

        failures++;
        final delaySeconds = failures >= 5
            ? 30
            : (1 << failures).clamp(2, 30).toInt();
        _emit(
          'retrying',
          '${_safeError(error)} • opnieuw proberen over ${delaySeconds}s',
        );

        await _disposeConnections();
        await _sleepInterruptible(Duration(seconds: delaySeconds));
      }
    }

    await _disposeConnections();
    _emit('stopped', 'Monitoring gestopt');
  }

  bool _cooldownPassed() {
    final last = _lastSkip;
    return last == null || DateTime.now().difference(last) >= const Duration(seconds: 5);
  }

  Future<void> skipNow() async {
    final lounge = _lounge;
    if (lounge == null || !lounge.isBound) {
      _emit('not ready', 'Nog geen actieve YouTube Lounge-sessie');
      return;
    }
    await _sendSkip(auto: false);
  }

  Future<void> _sendSkip({required bool auto}) async {
    final lounge = _lounge;
    if (lounge == null || _skipInFlight) {
      return;
    }

    _skipInFlight = true;
    try {
      await lounge.sendSkip();
      _lastSkip = DateTime.now();
      _skipCount++;
      _emit(
        'skipped',
        '${auto ? 'Auto-skip' : 'Handmatige skip'} verstuurd • totaal $_skipCount',
        extra: <String, dynamic>{'skipCount': _skipCount},
      );
    } catch (error) {
      _emit('skip failed', _safeError(error));
    } finally {
      _skipInFlight = false;
    }
  }

  Future<void> stop() async {
    _stopping = true;
    await _disposeConnections();
  }

  Future<void> _disposeConnections() async {
    final lounge = _lounge;
    _lounge = null;
    lounge?.close();

    final bridge = _castBridge;
    _castBridge = null;
    await bridge?.close();
  }

  Future<void> _sleepInterruptible(Duration duration) async {
    const slice = Duration(milliseconds: 250);
    var remaining = duration;
    while (!_stopping && remaining > Duration.zero) {
      final wait = remaining < slice ? remaining : slice;
      await Future<void>.delayed(wait);
      remaining -= wait;
    }
  }

  void _emit(
    String state,
    String message, {
    Map<String, dynamic> extra = const <String, dynamic>{},
  }) {
    onStatus(<String, dynamic>{
      'state': state,
      'message': message,
      'ip': ip,
      'time': DateTime.now().toIso8601String(),
      ...extra,
    });
  }

  String _safeError(Object error) {
    if (error is SocketException) {
      return 'Netwerkfout (${error.osError?.errorCode ?? 'socket'})';
    }
    if (error is TimeoutException) {
      return 'Timeout';
    }
    if (error is LoungeHttpException) {
      return 'YouTube Lounge HTTP ${error.statusCode}';
    }

    final text = error.toString();
    // Keep logs useful without ever exposing Lounge URLs/tokens.
    if (text.length > 160) {
      return '${text.substring(0, 160)}…';
    }
    return text;
  }
}
