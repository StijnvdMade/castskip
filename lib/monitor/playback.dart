import '../lounge/command.dart';
import '../lounge/events.dart';
import '../sponsor/sponsor_block.dart';
import 'autoplay.dart';
import 'model.dart';

/// Content time is independent of every ad's own currentTime. Capture the
/// projected content position once at the start of a break, then freeze it.
class Playback {
  Playback(this.now) : queue = Autoplay(now);
  final Autoplay queue;
  final Duration Function() now;
  static const freshness = Duration(seconds: 30);
  String? video, _listId, title;
  // A receiver can repeat the loading clock across multiple Lounge polls.
  // Track this per video, independently of the projected media-panel clock.
  bool _pastStart = false, _resetSample = false;
  int? _index;
  double? duration, _seconds;
  double _speed = 1;
  bool _playing = false, _restricted = false, _uncertain = false;
  Duration? _at, _began;
  Duration _lastSample = Duration.zero;
  int? _resume, _state;
  int revision = 0, attempts = 0;
  bool _blocked = false, _active = false;
  Duration? _lastReload, _confirmedActive, _correctionUntil;
  int? _correctTo;
  double? _expectedDuration;
  Duration? _identifiedAfterReload;
  bool _confirmedContent = false;

  MediaStatus status(int token, CastVolume? volume) => MediaStatus(
    revision: token,
    hasVideo: video != null,
    title: title,
    playing: !inBreak && (_state == 1 || _state == 2) ? _playing : null,
    ad: inBreak,
    seconds: position,
    duration: canLookup ? duration : null,
    speed: _speed,
    volume: volume,
  );

  void cancelCorrection() {
    _confirmedContent = false;
    _correctTo = null;
    _expectedDuration = null;
    _identifiedAfterReload = null;
    _correctionUntil = null;
  }

  void manualChange() {
    queue.reset();
    cancelCorrection();
    _at = null;
    _seconds = null;
    _state = null;
    _frozenAt = null;
    _playing = false;
  }

  final _attempted = <Segment>{};

  bool get inBreak => _began != null;
  bool get missingReloadPosition => inBreak && _resume == null && !_blocked;
  bool get canLookup =>
      video != null && !_restricted && duration != null && duration! > 0;
  bool needsSample(Duration interval) =>
      !inBreak && (_at == null || now() - _lastSample >= interval);
  bool get needsRefresh => needsSample(const Duration(seconds: 15));
  static const _recoveryWindow = Duration(seconds: 35);
  bool get recovering => _correctionUntil != null && now() <= _correctionUntil!;

  LoungeCommand? takeAutoplay() {
    if (inBreak || recovering || !_playing || !canLookup || position == null) {
      return null;
    }
    return queue.take();
  }

  bool get checkAfterReload {
    // After setPlaylist we need the main video's time, including on devices
    // that send an anonymous onStateChange before the next nowPlaying.
    if (_correctionUntil == null || _confirmedContent || _blocked) return false;
    final left = _correctionUntil! - now();
    // Avoid polling across a fresh ad signal. If the receiver never sends
    // ad-end, a stale signal must not suppress all subsequent status checks.
    final active = _confirmedActive;
    return left > Duration.zero &&
        left <= _recoveryWindow - const Duration(seconds: 2) &&
        (active == null || now() - active > const Duration(seconds: 5));
  }

  double? get position {
    if (_seconds == null ||
        _at == null ||
        _restricted ||
        _uncertain ||
        inBreak) {
      return null;
    }
    final current = now();
    if (current - _lastSample > freshness) return null;
    final age = current - _at!;
    final time =
        _seconds! + (_playing ? age.inMilliseconds / 1000 * _speed : 0);
    if (duration != null && time >= duration!) return null;
    return time;
  }

  void _endBreak() {
    if (inBreak) {
      _at = null;
      _seconds = null;
      _playing = false;
      _state = null;
      revision++;
    }
    _began = null;
    _resume = null;
    _confirmedActive = null;
    _active = false;
    _blocked = false;
    attempts = 0;
    _lastReload = null;
  }

  void _ad(AdUpdate ad) {
    if (ad.phase == AdPhase.ended) {
      _endBreak();
      return;
    }
    if (ad.contentId != null && ad.contentId != video) {
      _blocked = true;
      cancelCorrection();
    }
    // A skip-only update does not cancel an already observed break or
    // authorize a retry. Unknown states cannot start a break by themselves.
    if (ad.incomplete && inBreak) return;
    _active = ad.phase == AdPhase.active;
    if (!_active) {
      if (position != null) {
        _frozen = position;
        _frozenAt = _lastSample;
      }
      _uncertain = true;
      return;
    }
    if (!inBreak) {
      queue.reset();
      // A retry can follow a very brief restart at 0:00. Never replace the
      // original target with this interim position.
      _resume = recovering && _correctTo != null
          ? _correctTo
          : _anchor?.floor();
      _began = now();
      revision++;
    }
    _confirmedActive = now();
    // Supersede further reloads, but keep the target of an already sent
    // setPlaylist until we know where the main video actually resumed.
    if (ad.enabled) _blocked = true;
  }

  // A buffering/cued transition can precede the very first ad. Hold the
  // content sample through this transition, never take time from an ad.
  double? _frozen;
  Duration? _frozenAt;
  double? get _anchor {
    if (video == null || _restricted || _resetSample) return null;
    final value =
        position ??
        (_frozenAt != null && now() - _frozenAt! <= freshness ? _frozen : null);
    if (value == null ||
        value > 2147483647 ||
        (duration != null && value >= duration!)) {
      return null;
    }
    return value;
  }

  void _video(VideoUpdate v) {
    if (!recovering) cancelCorrection();
    // A receiver may tear down the old player before returning the same
    // video. A stopped/empty transition is not evidence of a new video.
    if (recovering &&
        (v.id == null || v.id == '' || v.id == video) &&
        (v.id == '' ||
            v.state == 0 ||
            v.state == -1 ||
            (v.state != 2 && v.duration == 0))) {
      _active = false;
      _confirmedActive = null;
      _confirmedContent = false;
      _identifiedAfterReload = null;
      _at = null;
      _state = null;
      _playing = false;
      return;
    }
    if (recovering && v.id == video) _identifiedAfterReload = now();
    final transient = v.state == 3 || v.state == 5 || v.state == null;
    if (inBreak && transient && (v.id == null || v.id == video)) {
      // Interstitial metadata isn't proof content has resumed.
      if (v.restricted) _blocked = true;
      return;
    }
    _endBreak();
    // onStateChange may arrive before the next nowPlaying. If the duration
    // jumps without an ID, wait for an identified video before acting again.
    final ambiguous =
        v.id == null &&
        duration != null &&
        v.duration != null &&
        (v.duration! - duration!).abs() > 2;
    if (ambiguous || (v.id != null && v.id != video)) {
      revision++;
      queue.reset(videoChanged: true);
      cancelCorrection();
      title = null;
      _pastStart = false;
      _resetSample = false;
      _frozenAt = null;
      video = validVideoId(v.id) ? v.id : null;
      _listId = null;
      _index = null;
      duration = null;
      _at = null;
      _seconds = null;
      _playing = false;
      _restricted = false;
      _speed = 1;
      _attempted.clear();
    }
    if (video == null) return;
    final previous = position;
    if (v.id == video && v.title != null) title = v.title;
    if ((previous ?? 0) >= 3) _pastStart = true;
    if ((v.state == 1 || v.state == 2) && v.seconds != null) {
      if (v.seconds! >= 3) _pastStart = true;
      // Only a new receiver sample can make the reload target reliable.
      // A zero in a playing/paused status can also occur on a cold attach.
      _resetSample = v.seconds! < 1 || (_pastStart && v.seconds! < 3);
    }
    _uncertain = false;
    if (v.listId != null) {
      if (v.listId != _listId) {
        queue.reset();
        _index = null;
      }
      _listId = RegExp(r'^[a-zA-Z0-9_-]{1,256}$').hasMatch(v.listId!)
          ? v.listId
          : null;
    }
    if (v.index != null && v.index! >= 0) {
      if (_index != null && v.index != _index) queue.reset();
      _index = v.index;
    }
    if (v.state == 0 || v.state == -1) queue.reset();
    _restricted = _restricted || v.restricted;
    if (v.duration != null) duration = v.duration;
    if (transient) {
      if (previous != null) {
        _frozen = previous;
        _frozenAt = _lastSample;
      } else if (!_pastStart &&
          _frozenAt == null &&
          v.id == video &&
          v.seconds != null &&
          v.state == 5 &&
          canLookup) {
        // Only an explicitly cued video can establish a pre-roll at zero.
        // Buffering by itself provides no trustworthy starting position.
        _frozen = v.seconds;
        _frozenAt = now();
      }
    } else {
      _frozenAt = null;
    }
    if (v.state == 1 && v.seconds == null && previous != null) {
      _frozen = previous;
      _frozenAt = _lastSample;
    }
    _state = v.state;
    _playing = v.state == 1;
    if (v.speed != null) _speed = v.speed!.clamp(.25, 4);
    _seconds = (v.state == 1 || v.state == 2) ? v.seconds : null;
    _at = _seconds == null ? null : now();
    if (_at != null) _lastSample = _at!;
    if (v.state == 2 ||
        v.restricted ||
        (_expectedDuration != null &&
            v.duration != null &&
            (v.duration! - _expectedDuration!).abs() > 2)) {
      cancelCorrection();
    } else if (_correctTo != null) {
      // nowPlaying (identity) and onStateChange (time) can arrive separately.
      final paired =
          _identifiedAfterReload != null &&
          now() - _identifiedAfterReload! <= const Duration(seconds: 3) &&
          v.duration != null &&
          _expectedDuration != null;
      // Even nowPlaying with the right ID can briefly say "playing at 0"
      // while setPlaylist is still loading. Do not spend the one seek then.
      _confirmedContent =
          (v.id == video || paired) &&
          _playing &&
          (v.seconds ?? 0) > 0 &&
          position != null;
      if (_confirmedContent && !_matchesRewind(position!)) {
        // The first echo of the old time can precede the actual restart.
        final echo =
            (_correctTo! - position!).abs() <= 2 &&
            _correctionUntil! - now() >
                _recoveryWindow - const Duration(seconds: 3);
        if (echo) {
          _confirmedContent = false;
        } else {
          cancelCorrection();
        }
      }
    }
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
          if (autoplay && !inBreak) queue.accept(update, video);
        case RateUpdate(:final speed):
          if (speed != null && !inBreak) {
            _seconds = position;
            _at = _seconds == null ? null : now();
            _speed = speed.clamp(.25, 4);
          }
      }
    }
    return offers;
  }

  LoungeCommand? takeReload(int delay, {int limit = 1}) {
    if (!_active ||
        _blocked ||
        _began == null ||
        _resume == null ||
        video == null ||
        attempts >= limit ||
        _confirmedActive == null) {
      return null;
    }
    final current = now();
    final elapsed = current - _began!;
    if (recovering &&
        _correctionUntil! - current >
            _recoveryWindow - const Duration(seconds: 3)) {
      return null;
    }
    if (elapsed < Duration(seconds: delay) ||
        elapsed > Duration(seconds: attempts == 0 ? 32 : 50)) {
      return null;
    }
    if (_lastReload != null &&
        (current - _lastReload! < const Duration(seconds: 3) ||
            _confirmedActive! <= _lastReload! ||
            current - _confirmedActive! > const Duration(seconds: 5))) {
      return null;
    }
    attempts++;
    _lastReload = current;
    _confirmedActive = null;
    _confirmedContent = false;
    _correctTo = _resume;
    _expectedDuration = duration;
    _identifiedAfterReload = null;
    _correctionUntil = current + _recoveryWindow;
    return LoungeCommand.reload(video!, _resume!, _listId, _index);
  }

  bool _matchesRewind(double actual) {
    if (!recovering || _correctTo == null) return false;
    final gap = _correctTo! - actual;
    final age = _recoveryWindow - (_correctionUntil! - now());
    // Correct small keyframe drift promptly. For larger gaps only accept
    // an unmistakable restart near zero, not an arbitrary backward seek.
    return gap >= 2 &&
        ((gap <= 15 && age <= const Duration(seconds: 15)) ||
            (gap > 15 && actual <= 12));
  }

  LoungeCommand? takeCorrection() {
    final target = _correctTo;
    if (!_confirmedContent ||
        target == null ||
        inBreak ||
        !_playing ||
        !canLookup ||
        position == null) {
      return null;
    }
    final valid = target < duration! && _matchesRewind(position!);
    cancelCorrection();
    if (!valid) return null;
    manualChange();
    return LoungeCommand.seek(target.toDouble(), action: Action.correct);
  }

  Segment? takeSegment(List<Segment> segments) {
    // A temporary restart at zero can put the player inside an intro.
    // Wait for the receiver to confirm where the video resumed.
    if (recovering) return null;
    final time = position;
    if (!_playing || !canLookup || time == null) return null;
    Segment? target;
    for (final s in segments) {
      if (s.start > time) break;
      if (s.end > time + .25 && s.end <= duration! && !_attempted.contains(s)) {
        _attempted.add(s);
        if (target == null || s.end > target.end) target = s;
      }
    }
    if (target != null) {
      cancelCorrection();
      // Wait for fresh receiver feedback instead of simulating a successful seek.
      _at = null;
      _seconds = null;
    }
    return target;
  }
}
