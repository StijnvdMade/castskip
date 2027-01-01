/// Two independent receiver samples, never extrapolated wall time. Repeated
/// values and multiple events in one poll cannot establish forward progress.
class PositionEvidence {
  ({Duration at, double seconds, double length})? _first;

  void clear() => _first = null;

  bool confirms(Duration now, double seconds, double length, double speed) {
    final old = _first;
    if (old != null) {
      final elapsed = now - old.at;
      if (elapsed < const Duration(milliseconds: 750)) return false;
      final advance = seconds - old.seconds;
      final predicted = elapsed.inMilliseconds / 1000 * speed;
      if (elapsed <= const Duration(seconds: 6) &&
          (old.length - length).abs() <= 2 &&
          advance > 0 &&
          (advance - predicted).abs() <= 1.25) {
        clear();
        return true;
      }
    }
    _first = (at: now, seconds: seconds, length: length);
    return false;
  }
}

/// One video's clock. Ad timestamps must never enter this class. Keep the
/// last actual observation separate from projections, freezes and rate changes.
class ContentClock {
  ContentClock(this.now);
  final Duration Function() now;
  static const freshness = Duration(seconds: 12);
  final _rewind = PositionEvidence();
  double speed = 1;
  double? length;
  double? _value, _observed, _beforeBreak;
  double? get lastReported => _observed;
  Duration? _at, _received;
  bool running = false, uncertain = false;

  bool matches(double? duration) =>
      duration == null || length == null || (duration - length!).abs() <= 2;

  double? get position {
    final current = now();
    if (_value == null || current - _received! > freshness) return null;
    final elapsed = (current - _at!).inMilliseconds / 1000;
    final value = _value! + (running ? elapsed * speed : 0);
    if (length != null && value >= length!) return null;
    return value;
  }

  // Keep the old position only as a guard against a suspicious first
  // measurement. Never project it or use it as a new target after an ad.
  void clear({bool afterAd = false}) {
    _beforeBreak = afterAd ? (_value ?? _observed ?? _beforeBreak) : null;
    _value = _observed = null;
    _received = _at = null;
    running = uncertain = false;
    _rewind.clear();
  }

  bool confirmsReturn(double seconds, double duration) =>
      _rewind.confirms(now(), seconds, duration, speed);

  void freeze() {
    _advance(false);
    _rewind.clear();
  }

  void _advance(bool play) {
    if (_value != null && running != play) {
      _value = position;
      _at = now();
    }
    running = play;
  }

  void rate(double? value) {
    if (value == null || value <= 0 || value == speed) return;
    if (running) {
      _value = position;
      _at = now();
    }
    speed = value.clamp(.25, 4);
  }

  /// A genuine user rewind can establish a new timeline. Until confirmed,
  /// preserve the previous trustworthy position for an intervening ad.
  void observe(double? seconds, {required bool play, bool cued = false}) {
    final previous = position ?? _observed ?? _beforeBreak;
    _advance(play);
    if (seconds == null) return;
    if (length != null && seconds >= length!) {
      uncertain = true;
      _rewind.clear();
      return;
    }
    if (_observed == seconds) return;
    final backwards =
        previous != null &&
        (previous - seconds > 2 || (previous >= 3 && seconds < 1));
    if (backwards || (previous == null && seconds < 1 && !cued)) {
      uncertain = true;
      if (!play ||
          length == null ||
          !_rewind.confirms(now(), seconds, length!, speed)) {
        return;
      }
    }
    _rewind.clear();
    uncertain = false;
    _beforeBreak = null;
    _observed = _value = seconds;
    _received = _at = now();
  }
}
