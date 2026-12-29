import '../lounge/command.dart';
import '../lounge/events.dart';

/// Both signals must come from the current video's Lounge session. A change
/// to the queue invalidates the pair even if the user later removes an item.
class Autoplay {
  Autoplay(this.now);
  final Duration Function() now;
  String? _candidate;
  Duration? _emptyAt, _suggestedAt;
  bool _requested = false;

  void reset({bool videoChanged = false}) {
    _candidate = null;
    _emptyAt = null;
    _suggestedAt = null;
    if (videoChanged) _requested = false;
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
          _emptyAt = now();
        }
      case QueueEvent.suggestion:
        final id = update.suggestion;
        _candidate = validVideoId(id) && id != video ? id : null;
        _suggestedAt = now();
    }
  }

  LoungeCommand? take() {
    final empty = _emptyAt, suggested = _suggestedAt;
    if (_requested ||
        empty == null ||
        suggested == null ||
        _candidate == null) {
      return null;
    }
    final time = now();
    // Allow a burst of queue changes to settle. Don't reuse old evidence.
    for (final stamp in [empty, suggested]) {
      final age = time - stamp;
      if (age < const Duration(seconds: 2) ||
          age > const Duration(seconds: 30)) {
        return null;
      }
    }
    _requested = true;
    return LoungeCommand.append(_candidate!);
  }
}
