import 'dart:async';

import '../lounge/command.dart';
import '../lounge/title.dart';
import '../sponsor/sponsor_block.dart';
import 'model.dart';
import 'playback.dart';

/// Lives for exactly one Lounge binding. Timers never retain a command:
/// they re-evaluate the current settings and receiver state when they fire.
class Automation {
  Automation({
    required this.now,
    required this.source,
    required this.titleSource,
    required this.publish,
    required this.send,
    required this.log,
    required this.busy,
    required this.reloadAllowed,
  }) : _started = now(),
       playback = Playback(now);

  final Duration Function() now;
  final SegmentSource Function() source;
  final TitleSource Function() titleSource;
  final void Function() publish;
  TitleSource? _titles;
  String? _titleRequest;
  final void Function(LoungeCommand) send;
  final void Function(String) log;
  final bool Function() busy, reloadAllowed;
  final Playback playback;

  Settings _settings = const Settings();
  Timer? _timer;
  Duration? _lastRefresh;
  String? _lastReason;
  int? _reasonRevision;
  final Duration _started;
  SegmentSource? _pending;
  String? _requested;
  List<Segment> _segments = const [];
  bool _closed = false;
  bool visible = false;
  bool get _enabled =>
      !_settings.diagnosis &&
      (_settings.fullControls || _settings.segmentsEnabled);

  void sync(Settings settings) {
    if (_closed) return;
    if (!settings.autoplayEnabled) playback.queue.reset();
    _settings = settings;
    _timer?.cancel();
    final video = playback.video;
    final wanted = visible && settings.fullControls && playback.title == null
        ? video
        : null;
    if (_titleRequest != wanted) {
      _titles?.close();
      _titles = null;
      _titleRequest = wanted;
      if (wanted != null) unawaited(_findTitle(wanted));
    }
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
    if (!settings.fullControls ||
        (!settings.reload && !playback.manualRecovery)) {
      playback.cancelCorrection();
    }
    if (!_enabled) return;
    _check();
  }

  Future<void> _findTitle(String id) async {
    final client = _titles = titleSource();
    try {
      final result = await client.fetch(id);
      if (_closed ||
          client != _titles ||
          id != playback.video ||
          result == null ||
          playback.title != null) {
        return;
      }
      playback.title = result;
      publish();
    } catch (_) {
      // A missing public title is harmless. Continue with the generic label.
    } finally {
      if (_titles == client) _titles = null;
    }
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
      if (_settings.reloadEnabled && !playback.reloadAttempted) {
        final reason =
            playback.reloadIssue(manual: false) ??
            (reloadAllowed() ? null : 'Herlaadlimiet bereikt.');
        if (reason != null) {
          if (_reasonRevision != playback.revision || _lastReason != reason) {
            _reasonRevision = playback.revision;
            _lastReason = reason;
            log('Geen herlading · $reason');
          }
        } else {
          final command = playback.takeReload(_settings.delay);
          if (command != null) {
            log('Herladen · doel ${command.fields['_currentTime']} s.');
            send(command);
            return;
          }
        }
      }
      _refresh();
      return;
    }
    if (playback.recovering) {
      final before = playback.measuredCorrectionTime;
      final correction = playback.takeCorrection();
      if (correction != null) {
        log(
          'Hervatcorrectie · van ${before!.floor()} s naar ${correction.fields['_newTime']} s.',
        );
        send(correction);
        return;
      }
      _refresh();
      return;
    }
    if (_settings.segmentsEnabled) {
      final match = playback.takeSegment(_segments);
      if (match != null) {
        log('SponsorBlock · ${match.category.label} overslaan.');
        send(LoungeCommand.seek(match.end));
        return;
      }
    }
    if (_settings.autoplayEnabled) {
      final command = playback.takeAutoplay();
      if (command != null) {
        send(command);
        return;
      }
    }
    _refresh();
  }

  void _refresh() {
    final current = now();
    final interval = Duration(seconds: _settings.sponsorOnly ? 10 : 2);
    final needsInitial =
        _lastRefresh == null &&
        (visible || _settings.needsPlayback) &&
        !playback.inBreak &&
        playback.position == null &&
        !playback.recovering;
    if (needsInitial || current - (_lastRefresh ?? _started) >= interval) {
      _lastRefresh = current;
      send(const LoungeCommand.refresh());
    }
  }

  void close() {
    _closed = true;
    _titles?.close();
    _titles = null;
    _timer?.cancel();
    _pending?.close();
    _pending = null;
  }
}
