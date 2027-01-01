import 'dart:async';

import '../lounge/command.dart';
import '../lounge/recommendation.dart';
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
    required this.recommendationSource,
    required this.publish,
    required this.send,
    required this.log,
    required this.busy,
    required this.reloadAllowed,
  }) : _started = now(),
       playback = Playback(now, log: log);

  final Duration Function() now;
  final SegmentSource Function() source;
  final TitleSource Function() titleSource;
  final RecommendationSource Function() recommendationSource;
  RecommendationSource? _recommendation;
  int? _lookupRevision;
  String? _lastQueueMessage;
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
  Timer? _segmentRetry;
  bool _retriedSegments = false;

  void networkRestored() {
    if (_closed || _segmentRetry?.isActive != true) return;
    _segmentRetry?.cancel();
    _retrySegments();
  }

  void _retrySegments() {
    if (_closed ||
        _pending != null ||
        _requested == null ||
        !_settings.segmentsEnabled ||
        !playback.canLookup) {
      return;
    }
    _retriedSegments = true;
    log('SponsorBlock · Segmenten opnieuw opvragen.');
    unawaited(
      _lookup(playback.video!, playback.duration!, _settings.categories),
    );
  }

  String? _requested;
  List<Segment> _segments = const [];
  bool _closed = false;
  bool visible = false;
  bool get _enabled =>
      !_settings.diagnosis &&
      (_settings.fullControls || _settings.segmentsEnabled);

  void sync(Settings settings) {
    if (_closed) return;
    if (!settings.fullControls ||
        (!settings.autoplayEnabled && _settings.autoplayEnabled)) {
      playback.disableAutoplay();
    }
    if (!settings.autoplayEnabled ||
        !playback.canAutoplay ||
        _lookupRevision != playback.queue.revision ||
        !playback.queue.needsSuggestion) {
      _recommendation?.close();
      _recommendation = null;
    }
    if (!settings.autoplayEnabled) _lastQueueMessage = null;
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
      _segmentRetry?.cancel();
      _retriedSegments = false;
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

  void _queueMessage(String message) {
    if (_lastQueueMessage == message) return;
    _lastQueueMessage = message;
    log('Autoplay · $message');
  }

  Future<void> _findRecommendation(String video) async {
    final client = _recommendation = recommendationSource();
    _lookupRevision = playback.queue.revision;
    _queueMessage('Geen tv-aanbeveling. YouTube wordt geraadpleegd.');
    String? result;
    var failed = false;
    try {
      result = await client.fetch(video);
    } catch (_) {
      failed = true;
    } finally {
      client.close();
    }
    if (_closed || client != _recommendation) return;
    _recommendation = null;
    if (!_settings.autoplayEnabled ||
        playback.video != video ||
        _lookupRevision != playback.queue.revision ||
        !playback.canAutoplay ||
        !playback.queue.needsSuggestion) {
      return;
    }
    playback.queue.lookupFinished(video, result);
    if (failed || result == null) {
      _queueMessage(
        failed
            ? 'Openbare aanbeveling niet bereikbaar.'
            : 'YouTube gaf geen bruikbare aanbeveling.',
      );
    }
    // A skip, a user action or a queue event may have arrived in the meantime.
    sync(_settings);
  }

  bool _autoplay() {
    if (!_settings.autoplayEnabled || !playback.canAutoplay) return false;
    final queue = playback.queue;
    if (playback.hasNext) {
      _queueMessage('Er staat al een volgende video klaar.');
      return false;
    }
    if (queue.requested) return false;
    if (!queue.empty) {
      _queueMessage('Wachten op bevestiging van een lege wachtrij.');
      return false;
    }
    final command = playback.takeAutoplay();
    if (command != null) {
      _queueMessage('Aanbeveling toevoegen aan de wachtrij.');
      send(command);
      return true;
    }
    if (_recommendation == null && queue.canLookup) {
      unawaited(_findRecommendation(playback.video!));
    }
    return false;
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
        if (!_retriedSegments) {
          _segmentRetry = Timer(const Duration(seconds: 15), _retrySegments);
        }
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
        log(
          'SponsorBlock · ${match.category.label} overslaan tot ${match.end.floor()} s.',
        );
        send(LoungeCommand.seek(match.end));
        return;
      }
    }
    if (_autoplay()) return;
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
    _segmentRetry?.cancel();
    _recommendation?.close();
    _recommendation = null;
    _titles?.close();
    _titles = null;
    _timer?.cancel();
    _pending?.close();
    _pending = null;
  }
}
