import '../lounge/command.dart';
import '../lounge/events.dart';
import '../sponsor/sponsor_block.dart';
import 'model.dart';

/// Content time is independent of every ad's own currentTime. Capture the
/// projected content position once at the start of a break, then freeze it.
class Playback {
  Playback(this.now);
  final Duration Function() now;
  static const freshness = Duration(seconds: 30);
  String? video, _listId;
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
  bool _confirmedContent = false;

  MediaStatus status(int token, CastVolume? volume) => MediaStatus(
    revision: token,
    hasVideo: video != null,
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
    _correctionUntil = null;
  }

  void manualChange() {
    cancelCorrection();
    _at = null;
    _seconds = null;
    _state = null;
    _frozenAt = null;
    _playing = false;
  }

  final _attempted = <Segment>{};

  bool get inBreak => _began != null;
  bool get canLookup =>
      video != null && !_restricted && duration != null && duration! > 0;
  bool needsSample(Duration interval) =>
      !inBreak && (_at == null || now() - _lastSample >= interval);
  bool get needsRefresh => needsSample(const Duration(seconds: 15));
  bool get checkAfterReload {
    // After setPlaylist we need the main video's time, including on devices
    // that send an anonymous onStateChange before the next nowPlaying.
    if (_correctionUntil == null || _confirmedContent || _blocked) return false;
    final left = _correctionUntil! - now();
    return left > Duration.zero &&
        left <= const Duration(seconds: 13) &&
        (!inBreak || _confirmedActive == null);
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
      final current = _anchor;
      final recentlyReloaded =
          _correctionUntil != null && now() <= _correctionUntil!;
      _resume = current?.floor() ?? (recentlyReloaded ? _correctTo : null);
      _began = now();
      revision++;
    }
    _confirmedActive = now();
    if (ad.enabled) {
      _blocked = true;
      cancelCorrection();
    }
  }

  // A buffering/cued transition can precede the very first ad. Hold the
  // content sample through this transition, never take time from an ad.
  double? _frozen;
  Duration? _frozenAt;
  double? get _anchor {
    if (video == null || _restricted) return null;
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
      cancelCorrection();
      _frozenAt = null;
      video = RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(v.id ?? '') ? v.id : null;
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
    _uncertain = false;
    if (v.listId != null) {
      if (v.listId != _listId) _index = null;
      _listId = RegExp(r'^[a-zA-Z0-9_-]{1,256}$').hasMatch(v.listId!)
          ? v.listId
          : null;
    }
    if (v.index != null && v.index! >= 0) _index = v.index;
    _restricted = _restricted || v.restricted;
    if (v.duration != null) duration = v.duration;
    if (transient) {
      if (previous != null) {
        _frozen = previous;
        _frozenAt = _lastSample;
      } else if (_frozenAt == null &&
          v.id == video &&
          v.seconds != null &&
          (v.state == 3 || v.state == 5) &&
          canLookup) {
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
    if (v.state == 2 || v.state == 0 || v.state == -1 || v.restricted) {
      cancelCorrection();
    } else if (v.id == video &&
        _playing &&
        _correctTo != null &&
        position != null) {
      // Accept only a small, measured rewind of the same video.
      _confirmedContent = true;
      final gap = _correctTo! - position!;
      if (gap < 2 || gap > 15) cancelCorrection();
    }
  }

  /// Process the entire batch before scheduling any side effects.
  List<AdUpdate> apply(List<PlaybackUpdate> batch) {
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
    _correctionUntil = current + const Duration(seconds: 15);
    return LoungeCommand.reload(video!, _resume!, _listId, _index);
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
    final gap = target - position!;
    final valid =
        now() <= _correctionUntil! &&
        target < duration! &&
        gap >= 2 &&
        gap <= 15;
    cancelCorrection();
    if (!valid) return null;
    manualChange();
    return LoungeCommand.seek(target.toDouble(), action: Action.correct);
  }

  Segment? takeSegment(List<Segment> segments) {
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
      // Wait for fresh receiver feedback instead of simulating a successful seek.
      _at = null;
      _seconds = null;
    }
    return target;
  }
}
