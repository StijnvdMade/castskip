import '../lounge/command.dart';
import '../lounge/events.dart';
import '../sponsor/sponsor_block.dart';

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
  int? _resume;
  bool _handled = false, _active = false;
  final _attempted = <Segment>{};

  bool get inBreak => _began != null;
  bool get canLookup =>
      video != null && !_restricted && duration != null && duration! > 0;
  bool get needsRefresh =>
      !inBreak &&
      (_at == null || now() - _lastSample >= const Duration(seconds: 15));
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
    }
    _began = null;
    _resume = null;
    _active = false;
    _handled = false;
  }

  void _ad(AdUpdate ad) {
    if (ad.phase == AdPhase.ended) {
      _endBreak();
      return;
    }
    _active = ad.phase == AdPhase.active;
    if (!_active) {
      _uncertain = true;
      return;
    }
    if (!inBreak) {
      final current = position;
      _resume = video == null || current == null || current > 2147483647
          ? null
          : current.floor();
      _began = now();
    }
    if (ad.enabled || (ad.contentId != null && ad.contentId != video)) {
      _handled = true;
    }
  }

  void _video(VideoUpdate v) {
    _endBreak();
    // onStateChange may arrive before the next nowPlaying. If the duration
    // jumps without an ID, wait for an identified video before acting again.
    final ambiguous =
        v.id == null &&
        duration != null &&
        v.duration != null &&
        (v.duration! - duration!).abs() > 2;
    if (ambiguous || (v.id != null && v.id != video)) {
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
    _playing = v.state == 1;
    if (v.speed != null) _speed = v.speed!.clamp(.25, 4);
    _seconds = (v.state == 1 || v.state == 2) ? v.seconds : null;
    _at = _seconds == null ? null : now();
    if (_at != null) _lastSample = _at!;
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
          if (revoke) {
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

  LoungeCommand? takeReload(int delay) {
    if (!_active ||
        _handled ||
        _began == null ||
        _resume == null ||
        video == null ||
        _at == null) {
      return null;
    }
    // Freshness was verified at the start of the break. Do not count
    // requested wait time as playback or reuse a timer after a long sleep.
    final elapsed = now() - _began!;
    if (elapsed < Duration(seconds: delay) ||
        elapsed > const Duration(seconds: 32)) {
      return null;
    }
    _handled = true;
    return LoungeCommand.reload(video!, _resume!, _listId, _index);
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
