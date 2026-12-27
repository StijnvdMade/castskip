import 'dart:async';

import 'package:cast/device.dart';
import 'package:cast/session.dart';
import 'package:cast/session_manager.dart';

class YouTubeCastBridge {
  YouTubeCastBridge({
    required this.ip,
    this.timeout = const Duration(seconds: 10),
  });

  static const youtubeAppId = '233637DE';
  static const youtubeNamespace = 'urn:x-cast:com.google.youtube.mdx';

  final String ip;
  final Duration timeout;

  CastSession? _session;
  StreamSubscription<Map<String, dynamic>>? _messageSubscription;
  Completer<String>? _screenIdCompleter;
  Completer<void>? _youtubeReceiverCompleter;

  Future<String> connectAndGetScreenId() async {
    await close();

    _screenIdCompleter = Completer<String>();
    _youtubeReceiverCompleter = Completer<void>();

    final device = CastDevice(
      serviceName: 'manual-$ip',
      name: 'Chromecast $ip',
      host: ip,
      port: 8009,
    );

    final session = await CastSessionManager().startSession(device, timeout);
    _session = session;

    _messageSubscription = session.messageStream.listen(
      _onMessage,
      onError: (Object error, StackTrace stackTrace) {
        if (!(_screenIdCompleter?.isCompleted ?? true)) {
          _screenIdCompleter!.completeError(error, stackTrace);
        }
      },
    );

    // A receiver GET_STATUS response gives the cast package the active
    // application's transportId. It then automatically CONNECTs to that app.
    session.sendMessage(CastSession.kNamespaceReceiver, <String, dynamic>{
      'type': 'GET_STATUS',
      'requestId': 1,
    });

    await _youtubeReceiverCompleter!.future.timeout(timeout);

    session.sendMessage(youtubeNamespace, <String, dynamic>{
      'type': 'getMdxSessionStatus',
    });

    return _screenIdCompleter!.future.timeout(timeout);
  }

  void _onMessage(Map<String, dynamic> message) {
    final type = message['type'];

    if (type == 'RECEIVER_STATUS') {
      final status = message['status'];
      if (status is! Map || status['applications'] is! List) {
        return;
      }

      final apps = status['applications'] as List;
      if (apps.isEmpty || apps.first is! Map) {
        if (!(_youtubeReceiverCompleter?.isCompleted ?? true)) {
          _youtubeReceiverCompleter!.completeError(
            StateError('No Cast application is running. Start YouTube first.'),
          );
        }
        return;
      }

      final app = Map<String, dynamic>.from(apps.first as Map);
      final appId = app['appId']?.toString();
      final universalAppId = app['universalAppId']?.toString();
      final displayName = app['displayName']?.toString().toLowerCase() ?? '';

      final isYouTube = appId == youtubeAppId ||
          universalAppId == youtubeAppId ||
          displayName.contains('youtube');

      if (!isYouTube) {
        if (!(_youtubeReceiverCompleter?.isCompleted ?? true)) {
          _youtubeReceiverCompleter!.completeError(
            StateError(
              'Active Cast app is ${app['displayName'] ?? appId ?? 'unknown'}, not YouTube.',
            ),
          );
        }
        return;
      }

      if (!(_youtubeReceiverCompleter?.isCompleted ?? true)) {
        // CastSession handles the app transport CONNECT before publishing this
        // RECEIVER_STATUS to messageStream.
        _youtubeReceiverCompleter!.complete();
      }
      return;
    }

    if (type == 'mdxSessionStatus') {
      final data = message['data'];
      if (data is! Map) {
        return;
      }
      final screenId = data['screenId'];
      if (screenId is String && screenId.isNotEmpty) {
        if (!(_screenIdCompleter?.isCompleted ?? true)) {
          _screenIdCompleter!.complete(screenId);
        }
      }
    }
  }

  Future<void> close() async {
    await _messageSubscription?.cancel();
    _messageSubscription = null;

    final session = _session;
    _session = null;
    if (session != null) {
      try {
        await CastSessionManager().endSession(session.sessionId);
      } catch (_) {
        try {
          await session.close();
        } catch (_) {}
      }
    }
  }
}
