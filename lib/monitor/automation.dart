import 'dart:async';

import '../lounge/command.dart';
import '../sponsor/sponsor_block.dart';
import 'model.dart';
import 'playback.dart';

/// Lives for exactly one Lounge binding. Timers never retain a command:
/// they re-evaluate the current settings and receiver state when they fire.
class Automation {
  Automation({
    required this.now,
    required this.source,
    required this.send,
    required this.log,
    required this.busy,
    required this.reloadAllowed,
  }) : playback = Playback(now);

  final Duration Function() now;
  final SegmentSource Function() source;
  final void Function(LoungeCommand) send;
  final void Function(String) log;
  final bool Function() busy, reloadAllowed;
  final Playback playback;

  Settings _settings = const Settings();
  Timer? _timer;
  Duration? _lastRefresh;
  SegmentSource? _pending;
  String? _requested;
  List<Segment> _segments = const [];
  bool _closed = false;
  bool visible = false;
  bool get _enabled =>
      !_settings.diagnosis && (visible || _settings.needsPlayback);

  void sync(Settings settings) {
    if (_closed) return;
    _settings = settings;
    _timer?.cancel();
    final video = playback.video;
    final key = settings.segmentsEnabled && playback.canLookup
        ? '$video/${playback.duration}/${settings.categories.map((c) => c.key).join(",")}'
        : null;
    if (_requested != key) {
      _pending?.close();
      _pending = null;
      _requested = key;
      _segments = const [];
      if (key != null) {
        unawaited(_lookup(video!, playback.duration!, settings.categories));
      }
    }
    if (!settings.reload || settings.diagnosis) playback.cancelCorrection();
    if (!_enabled) return;
    _check();
  }

  Future<void> _lookup(
    String id,
    double duration,
    Set<SegmentCategory> categories,
  ) async {
    final client = _pending = source();
    try {
      final results = await client.fetch(id, duration, categories);
      if (_closed || _pending != client) return;
      _segments = results;
      log(
        results.isEmpty
            ? 'SponsorBlock · Geen passende segmenten.'
            : 'SponsorBlock · ${results.length} segmenten gevonden.',
      );
    } catch (_) {
      if (!_closed && _pending == client) {
        log('SponsorBlock niet bereikbaar. De monitor blijft actief.');
      }
    } finally {
      if (_pending == client) _pending = null;
    }
  }

  void _check() {
    if (_closed || !_enabled) return;
    final ad = playback.inBreak;
    _timer = Timer(
      Duration(milliseconds: ad || _segments.isNotEmpty ? 250 : 1000),
      _check,
    );
    if (busy()) return;
    if (ad) {
      if (_settings.reload && reloadAllowed()) {
        final command = playback.takeReload(
          _settings.delay,
          limit: _settings.attempts,
        );
        if (command != null) {
          log(
            'Herladen · poging ${playback.attempts} van ${_settings.attempts}.',
          );
          send(command);
          return;
        }
      }
      if (_settings.reload && playback.checkAfterReload) {
        _refresh(const Duration(seconds: 3));
      }
      return;
    }
    if (_settings.reload) {
      if (playback.checkAfterReload) {
        _refresh(const Duration(seconds: 3));
        return;
      }
      final correction = playback.takeCorrection();
      if (correction != null) {
        send(correction);
        return;
      }
    }
    if (_settings.segmentsEnabled) {
      final match = playback.takeSegment(_segments);
      if (match != null) {
        log('SponsorBlock · ${match.category.label} overslaan.');
        send(LoungeCommand.seek(match.end));
        return;
      }
    }
    final interval = Duration(
      seconds: _settings.reload
          ? 5
          : visible
          ? 8
          : 15,
    );
    if (playback.needsSample(interval)) _refresh(interval);
  }

  void _refresh(Duration interval) {
    if (_lastRefresh == null || now() - _lastRefresh! >= interval) {
      _lastRefresh = now();
      send(const LoungeCommand.refresh());
    }
  }

  void close() {
    _closed = true;
    _timer?.cancel();
    _pending?.close();
    _pending = null;
  }
}
