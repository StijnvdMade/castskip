import '../lounge/command.dart';
import '../lounge/events.dart';
import '../sponsor/sponsor_block.dart';
import 'autoplay.dart';
import 'content_clock.dart';
import 'model.dart';

/// Immutable for the entire ad break, including a manual reload.
typedef _Target = ({
  String id,
  int seconds,
  double duration,
  String? list,
  int? index,
});

class Playback {
  Playback(this.now, {this.log})
    : queue = Autoplay(now),
      _clock = ContentClock(now);
  final Autoplay queue;
  final void Function(String)? log;
  bool get hasNext => _hasNext == true;
  // Only for the first video of a fresh Lounge binding. Some receivers
  // report navigation and up-next before the first nowPlaying.
  final _initialQueue = <QueueUpdate>[];
  Duration? _initialAt;
  final Duration Function() now;
  ContentClock _clock;
  String? video, _listId, title;
  int? _index, _state;
  bool _restricted = false, _ambiguous = false;
  final _attempted = <Segment>{};
  int revision = 0;
  Duration? _began, _emptyQueueAt;
  bool _active = false,
      _blocked = false,
      _skippable = false,
      _attemptedReload = false;
  _Target? _resume, _restore;
  static const _window = Duration(seconds: 35);
  Duration? _sentAt, _identified, _confirmedAt;
  final _evidence = PositionEvidence();
  double? _confirmedTime;
  bool _manualRestore = false, _unidentifiedChange = false;
  bool? _hasNext;
  ({double seconds, Duration at})? _seek;

  bool get inBreak => _began != null;
  bool get reloadAttempted => _attemptedReload;
  bool get _playing => _state == 1 && !inBreak;
  bool get canLookup =>
      video != null && !_restricted && !_ambiguous && duration != null;
  double? get duration => _clock.length;
  double? get position =>
      inBreak || _restricted || _ambiguous ? null : _clock.position;
  bool get recovering => _restore != null && now() - _sentAt! <= _window;
  bool get manualRecovery => recovering && _manualRestore;
  double? get measuredCorrectionTime => _confirmedTime;

  MediaStatus status(int token, CastVolume? volume) => MediaStatus(
    revision: token,
    hasVideo: video != null,
    title: title,
    playing: !inBreak && (_state == 1 || _state == 2) ? _playing : null,
    ad: inBreak,
    seconds: position,
    duration: canLookup ? duration : null,
    speed: _clock.speed,
    volume: volume,
    reloadIssue: reloadIssue(manual: true),
  );

  void _clearEvidence() {
    _identified = _confirmedAt = null;
    _confirmedTime = null;
    _evidence.clear();
  }

  void cancelCorrection() {
    _restore = null;
    _sentAt = null;
    _manualRestore = false;
    _clearEvidence();
  }

  void manualChange({double? seekTo}) {
    queue.reset();
    _resetPosition(seekTo);
  }

  // A validated segment jump changes time, not the current queue. Still
  // require a new playback sample before acting on the queue.
  void _resetPosition([double? seekTo]) {
    _seek = seekTo == null ? null : (seconds: seekTo, at: now());
    cancelCorrection();
    _clock.clear();
    _state = null;
  }

  bool get canAutoplay =>
      !recovering &&
      _playing &&
      canLookup &&
      !_clock.uncertain &&
      position != null;

  LoungeCommand? takeAutoplay() => canAutoplay ? queue.take() : null;

  _Target? get _target {
    final time = _clock.position;
    if (video == null ||
        _restricted ||
        duration == null ||
        time == null ||
        time >= duration! ||
        time > 2147483647) {
      return null;
    }
    return (
      id: video!,
      seconds: time.floor(),
      duration: duration!,
      list: _listId,
      index: _index,
    );
  }

  void _endBreak({bool explicit = false}) {
    if (inBreak) {
      _clock.clear(afterAd: explicit && !recovering);
      _state = null;
      revision++;
    }
    _began = null;
    _resume = null;
    _active = _blocked = _skippable = _attemptedReload = false;
  }

  void _ad(AdUpdate ad) {
    if (ad.phase == AdPhase.ended) {
      _endBreak(explicit: true);
      return;
    }
    if (ad.contentId != null && ad.contentId != video) {
      _blocked = true;
      cancelCorrection();
    }
    if (ad.phase == AdPhase.active &&
        ad.contentId != null &&
        ad.contentId == video) {
      _unidentifiedChange = false;
    }
    if (ad.incomplete && inBreak && !ad.skippable) return;
    if (ad.skippable) _skippable = true;
    if (ad.phase != AdPhase.active) {
      if (!ad.incomplete) _active = false;
      if (ad.phase == AdPhase.paused || !ad.incomplete) {
        _clock.freeze();
        _clearEvidence();
      }
      return;
    }
    _clearEvidence();
    _clock.freeze();
    if (!inBreak) {
      queue.reset();
      _resume = recovering ? _restore : _target;
      _attemptedReload = recovering;
      _began = now();
      revision++;
    }
    _active = true;
    if (ad.enabled) _blocked = true;
  }

  void _newVideo(String? id) {
    _endBreak();
    revision++;
    queue.reset(videoChanged: true);
    cancelCorrection();
    _clock = ContentClock(now);
    video = validVideoId(id) ? id : null;
    title = _listId = null;
    _index = _state = null;
    _emptyQueueAt = null;
    _seek = null;
    _hasNext = null;
    _restricted = _ambiguous = _unidentifiedChange = false;
    _attempted.clear();
  }

  void _queueChanged() {
    _hasNext = null;
    revision++;
    _emptyQueueAt = null;
    queue.reset();
    cancelCorrection();
    if (inBreak) {
      _blocked = true;
      _resume = null;
    }
  }

  void _playlist(VideoUpdate v) {
    if (v.listId != null) {
      final list = RegExp(r'^[a-zA-Z0-9_-]{1,256}$').hasMatch(v.listId!)
          ? v.listId
          : null;
      if (list != _listId) {
        _queueChanged();
        _index = null;
        _listId = list;
      }
    }
    if (v.index != null) {
      final index = v.index! >= 0 ? v.index : null;
      if (index != _index) {
        if (_index != null || recovering || inBreak) _queueChanged();
        _index = index;
      }
    }
  }

  void _video(VideoUpdate v) {
    if (!recovering) cancelCorrection();
    final same = v.id == null || v.id == video || v.id == '';
    final stopped = v.state == 0 || v.state == -1 || v.id == '';
    if (same &&
        (inBreak || recovering) &&
        (stopped || (v.duration == 0 && v.state != 2))) {
      _clearEvidence();
      return;
    }
    if (stopped &&
        !inBreak &&
        _state != null &&
        video != null &&
        (v.id == null || v.id == '' || v.id == video)) {
      final last = _clock.lastReported;
      final length = duration;
      final label = v.state == 0 ? 'Video afgelopen' : 'Afspeelstatus gewist';
      if (last != null && length != null) {
        log?.call(
          '$label · laatste videometing ${last.floor()} van ${length.floor()} s.',
        );
      }
    }
    if (v.id != null && v.id != video) _newVideo(v.id);
    if (video == null) return;
    if (v.restricted) {
      _restricted = true;
      if (inBreak) _blocked = true;
      cancelCorrection();
    }
    if (stopped) {
      queue.reset();
      _clock.clear();
      _state = null;
      return;
    }
    if (!_clock.matches(v.duration)) {
      // A receiver may briefly report an ad's length on the content channel.
      // It cannot redefine the timeline, or confirm a corrective seek.
      _ambiguous = true;
      if (v.id == null) _unidentifiedChange = true;
      _clock.freeze();
      _clearEvidence();
      if (!inBreak && v.id == video) cancelCorrection();
      return;
    }
    if (_ambiguous && (v.duration == null || v.id != video)) return;
    _ambiguous = _unidentifiedChange = false;
    if (v.duration != null && v.duration! > 0) _clock.length ??= v.duration;
    _playlist(v);
    if (recovering && v.id == video) _identified = now();
    if (inBreak) {
      // Never use a timer or an empty status as evidence of playback.
      if ((v.state != 1 && v.state != 2) ||
          v.seconds == null ||
          v.duration == null ||
          v.id == '') {
        return;
      }
      if (_active &&
          v.state == 1 &&
          (v.seconds! < 1 || v.seconds == _clock.lastReported)) {
        return;
      }
      if (v.state == 2) {
        _active = false;
        cancelCorrection();
        return;
      }
      // A regular status can briefly show the ad clock. Without an explicit
      // end, require progress before treating a rewind as resumed content.
      // An active ad in between freezes the clock and clears this evidence.
      final target = _resume;
      if (!recovering &&
          target != null &&
          target.seconds - v.seconds! > 2 &&
          !_clock.confirmsReturn(v.seconds!, v.duration!)) {
        _active = false;
        return;
      }
      _endBreak();
    }
    if (v.id == video && v.title != null) title = v.title;
    _clock.rate(v.speed);
    if (v.state != null) _state = v.state;
    if (_state == 1 || _state == 2) {
      final seek = _seek;
      if (seek != null && now() - seek.at <= const Duration(seconds: 6)) {
        // Ignore an in-flight reply to getNowPlaying from before a manual seek.
        if (v.seconds == null || (v.seconds! - seek.seconds).abs() > 3) return;
        _clock.observe(v.seconds, play: _state == 1, cued: true);
      } else {
        _clock.observe(v.seconds, play: _state == 1);
      }
      _seek = null;
    } else {
      _clock.freeze();
      if (v.state == 5 &&
          v.id == video &&
          _clock.position == null &&
          canLookup) {
        _clock.observe(v.seconds, play: false, cued: true);
      }
    }
    if (_state == 2) {
      cancelCorrection();
    } else if (recovering) {
      _observeRecovery(v);
    }
  }

  void _observeRecovery(VideoUpdate v) {
    final target = _restore!;
    final seconds = v.seconds;
    if (v.state != 1 ||
        seconds == null ||
        v.duration == null ||
        _identified == null ||
        now() - _identified! > const Duration(seconds: 3) ||
        (v.duration! - target.duration).abs() > 2 ||
        seconds >= target.duration) {
      if (v.state != null && v.state != 1) _clearEvidence();
      return;
    }
    final gap = target.seconds - seconds;
    final age = now() - _sentAt!;
    if (gap < 2) {
      // The old timestamp can echo once before the replacement loads.
      _clearEvidence();
      if (age >= const Duration(seconds: 3) || gap < -2) cancelCorrection();
      return;
    }
    if (!_evidence.confirms(now(), seconds, target.duration, _clock.speed)) {
      return;
    }
    _confirmedTime = seconds;
    _confirmedAt = now();
  }

  void _navigation(QueueUpdate update, bool autoplay) {
    if (update.owner != null && update.owner != video) return;
    if (update.kind == QueueEvent.modified) {
      _queueChanged();
      _listId = null;
      _index = null;
    } else if (update.kind == QueueEvent.availability) {
      if (_hasNext != null &&
          update.hasNext != null &&
          update.hasNext != _hasNext) {
        _queueChanged();
      }
      _hasNext = update.hasNext;
      _emptyQueueAt = update.hasNext == false ? now() : null;
    }
    // Navigation can arrive during a pre-roll. The actual append still
    // requires current, playing content, never an ad or a live stream.
    if (autoplay) queue.accept(update, video);
  }

  void disableAutoplay() {
    _initialQueue.clear();
    queue.reset();
  }

  /// Process the entire batch before scheduling any side effects.
  List<AdUpdate> apply(List<PlaybackUpdate> batch, {bool autoplay = false}) {
    final offers = <AdUpdate>[];
    for (final update in batch) {
      switch (update) {
        case AdUpdate():
          _ad(update);
          offers.add(update);
        case VideoUpdate(state: 1081):
          final ad = AdUpdate(
            false,
            'Reclame actief',
            phase: AdPhase.active,
            contentId: update.id,
          );
          _ad(ad);
          offers.add(ad);
        case VideoUpdate():
          final revoke = inBreak;
          _video(update);
          if (_initialQueue.isNotEmpty &&
              (video != null || update.id == '' || update.state == 0)) {
            if (autoplay &&
                video != null &&
                now() - _initialAt! <= const Duration(seconds: 3)) {
              for (final early in _initialQueue) {
                _navigation(early, true);
              }
            }
            _initialQueue.clear();
          }
          if (revoke && !inBreak) {
            offers.add(
              const AdUpdate(
                false,
                'Nieuwe afspeelstatus',
                phase: AdPhase.ended,
              ),
            );
          }
        case QueueUpdate():
          if (autoplay && video == null && revision == 0) {
            if (update.kind == QueueEvent.modified || update.hasNext == true) {
              _initialQueue.clear();
            }
            if (update.kind != QueueEvent.modified) {
              _initialQueue.removeWhere((old) => old.kind == update.kind);
              if (_initialQueue.isEmpty) _initialAt = now();
              _initialQueue.add(update);
            }
          } else {
            _navigation(update, autoplay);
          }
        case RateUpdate(:final speed):
          if (!inBreak) _clock.rate(speed);
      }
    }
    return offers;
  }

  String? reloadIssue({required bool manual}) {
    if (_restricted) return 'Livevideo of zoeken niet beschikbaar.';
    if (_unidentifiedChange) return 'Wachten op bevestiging van de video.';
    if (_blocked) return 'Skipaanbod of afspeellijst gewijzigd.';
    if (inBreak && !_active) return 'Reclame gepauzeerd of niet bevestigd.';
    if (!manual && _skippable) {
      return 'YouTube meldt een overslaanbare reclame.';
    }
    if (_attemptedReload || recovering) return 'Al een herlaadpoging gedaan.';
    if (inBreak && now() - _began! > const Duration(seconds: 32)) {
      return 'De reclamepositie is verlopen.';
    }
    final point = inBreak ? _resume : _target;
    if (point == null || (!inBreak && (_ambiguous || _clock.uncertain))) {
      return 'Geen betrouwbare videopositie.';
    }
    if (!manual &&
        point.list == null &&
        (_emptyQueueAt == null ||
            now() - _emptyQueueAt! > const Duration(seconds: 30))) {
      return 'Wachtrij onbekend. Herlaad desgewenst handmatig.';
    }
    return null;
  }

  LoungeCommand? takeReload(int delay, {bool manual = false}) {
    if (!manual && (!inBreak || now() - _began! < Duration(seconds: delay))) {
      return null;
    }
    if (reloadIssue(manual: manual) != null) return null;
    final point = (inBreak ? _resume : _target)!;
    _attemptedReload = inBreak;
    _restore = point;
    _sentAt = now();
    _manualRestore = manual;
    _clearEvidence();
    queue.reset();
    return LoungeCommand.reload(
      point.id,
      point.seconds,
      point.list,
      point.index,
    );
  }

  LoungeCommand? takeCorrection() {
    final target = _restore;
    if (target == null ||
        !recovering ||
        _confirmedAt == null ||
        now() - _confirmedAt! > const Duration(seconds: 2) ||
        !_playing ||
        !canLookup ||
        target.id != video ||
        target.list != _listId ||
        target.index != _index ||
        target.seconds >= duration!) {
      return null;
    }
    manualChange();
    return LoungeCommand.seek(
      target.seconds.toDouble(),
      action: Action.correct,
    );
  }

  Segment? takeSegment(List<Segment> segments) {
    if (recovering || _clock.uncertain) return null;
    final time = position;
    if (!_playing || !canLookup || time == null) return null;
    Segment? target;
    for (final s in segments) {
      if (s.start > time) break;
      if (s.end > time + .25 && s.end <= duration! && !_attempted.contains(s)) {
        _attempted.add(s);
        if (duration! - s.end <= 3) {
          log?.call(
            'SponsorBlock · ${s.category.label} loopt tot het einde. Geen sprong.',
          );
          continue;
        }
        if (target == null || s.end > target.end) target = s;
      }
    }
    if (target != null) _resetPosition();
    return target;
  }
}
