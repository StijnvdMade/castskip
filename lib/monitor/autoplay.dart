import '../lounge/command.dart';
import '../lounge/events.dart';

/// Repeated polls renew the validity of an observation without postponing
/// the end of the settling period. A gap in coverage starts it over.
class _Signal {
  Duration? _since, _last;

  bool fresh(Duration now) =>
      _last != null && now - _last! <= const Duration(seconds: 30);

  bool stable(Duration now) =>
      fresh(now) && now - _since! >= const Duration(seconds: 2);

  void observe(Duration now) {
    if (!fresh(now)) _since = now;
    _last = now;
  }

  void clear() => _since = _last = null;
}

/// One recommendation per playing video. A public lookup may supply a
/// suggestion, never evidence that the actual receiver queue is empty.
class Autoplay {
  Autoplay(this.now);
  final Duration Function() now;
  final _empty = _Signal(), _suggested = _Signal();
  String? _candidate, _fallback;
  Duration? _fallbackAt;
  bool _requested = false, _checked = false;
  int _revision = 0;
  int get revision => _revision;
  bool get requested => _requested;
  bool get empty => _empty.fresh(now());
  bool get _hasCandidate => _candidate != null && _suggested.fresh(now());
  bool get needsSuggestion =>
      !_requested && _empty.stable(now()) && !_hasCandidate;
  bool get canLookup => !_checked && needsSuggestion;

  void reset({bool videoChanged = false}) {
    _revision++;
    _candidate = _fallback = null;
    _fallbackAt = null;
    _empty.clear();
    _suggested.clear();
    if (videoChanged) _requested = _checked = false;
  }

  void accept(QueueUpdate update, String? video) {
    if (_requested || video == null) return;
    if (update.owner != null && update.owner != video) {
      reset();
      return;
    }
    switch (update.kind) {
      case QueueEvent.modified:
        reset();
      case QueueEvent.availability:
        if (update.hasNext != false) {
          reset();
        } else {
          _empty.observe(now());
        }
      case QueueEvent.suggestion:
        final id = update.suggestion;
        if (_candidate != id) _suggested.clear();
        _candidate = validVideoId(id) && id != video ? id : null;
        if (_candidate != null) {
          _fallback = null;
          _suggested.observe(now());
        }
    }
  }

  void lookupFinished(String video, String? result) {
    _checked = true;
    if (needsSuggestion && validVideoId(result) && result != video) {
      _fallback = result;
      _fallbackAt = now();
    }
  }

  LoungeCommand? take() {
    final time = now();
    if (_requested || !_empty.stable(time)) return null;
    String? id;
    if (_hasCandidate) {
      if (!_suggested.stable(time)) return null;
      id = _candidate;
    } else if (_fallbackAt != null &&
        time - _fallbackAt! <= const Duration(seconds: 30)) {
      id = _fallback;
    }
    if (id == null) return null;
    _requested = true;
    return LoungeCommand.append(id);
  }
}
