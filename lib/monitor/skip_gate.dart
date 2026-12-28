import '../lounge/events.dart';

/// An offer is issued only from the last state in a batch. Consuming it is
/// synchronous, before any I/O. A new enabled event alone cannot re-arm a
/// consumed break. Only a disabled/end update can.
class SkipGate {
  SkipGate(this.now);
  final Duration Function() now;
  static const lifetime = Duration(seconds: 5);
  Duration? _lastAttempt, _expires;
  bool _consumed = false;
  int _serial = 0;
  int? _offer;

  int? get current {
    if (_expires == null || now() >= _expires!) return null;
    return _offer;
  }

  void update(List<AdUpdate> updates) {
    if (updates.isEmpty) return;
    invalidate();
    for (final update in updates) {
      if (!update.enabled) _consumed = false;
    }
    if (!updates.last.enabled || _consumed) return;
    if (_lastAttempt != null && now() - _lastAttempt! < lifetime) return;
    _offer = ++_serial;
    _expires = now() + lifetime;
  }

  bool take(int offer) {
    if (offer != current) return false;
    invalidate();
    _consumed = true;
    _lastAttempt = now();
    return true;
  }

  void invalidate() {
    _offer = null;
    _expires = null;
  }

  void reset() {
    invalidate();
    _consumed = false;
  }
}
