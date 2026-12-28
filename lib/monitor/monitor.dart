import 'dart:async';
import 'dart:math';

import '../cast/receiver.dart';
import '../lounge/client.dart';
import '../lounge/events.dart';
import 'failure.dart';
import 'model.dart';
import 'skip_gate.dart';

/// Sole owner of an attempt, including the Cast watchdog, long poll and
/// outstanding command. Invalidate the generation *before* cancelling I/O.
class Monitor {
  Monitor(
    this.emit, {
    this.castFactory = Receiver.new,
    this.loungeFactory = Lounge.new,
    Duration Function()? now,
    Random? random,
  }) : _gate = SkipGate(now ?? _clock()),
       _random = random ?? Random();
  final void Function(Snapshot) emit;
  final CastLink Function() castFactory;
  final LoungeLink Function(String) loungeFactory;
  final SkipGate _gate;
  final Random _random;
  final _clientId = newClientId();
  final _log = <String>[];
  static Duration Function() _clock() {
    final watch = Stopwatch()..start();
    return () => watch.elapsed;
  }

  CastLink? _cast;
  LoungeLink? _lounge;
  Settings _settings = const Settings();
  Timer? _retry, _expiry, _nextPoll;
  int _generation = 0, _failures = 0, _sent = 0;
  bool _sending = false;
  Snapshot state = const Snapshot();

  void start(Settings settings) {
    if (!Settings.validIp(settings.ip)) throw const FormatException('IP');
    if (state.running && settings.ip == _settings.ip) {
      configure(settings);
      return;
    }
    _cancel();
    _settings = settings;
    _failures = _sent = 0;
    _gate.reset();
    _connect();
  }

  void configure(Settings settings) {
    if (state.running && settings.ip != _settings.ip) {
      start(settings);
      return;
    }
    final changed =
        settings.diagnosis != _settings.diagnosis ||
        settings.automatic != _settings.automatic;
    _settings = settings;
    if (changed && state.phase == Phase.available) {
      _clearOffer();
      _show(Phase.monitoring, 'Modus gewijzigd. Wachten op een nieuw signaal.');
    }
  }

  void _connect() {
    final generation = ++_generation;
    _show(Phase.connecting, 'Verbinding maken via Cast V2 op poort 8009.');
    unawaited(_watch(generation));
  }

  Future<void> _watch(int generation) async {
    try {
      final cast = _cast = castFactory();
      await cast.watch(
        _settings.ip,
        (phase) {
          if (generation != _generation || phase == state.phase) return;
          if (phase == Phase.waiting) {
            _gate.reset();
            _show(phase, 'Cast is bereikbaar. Start YouTube op de ontvanger.');
          } else if (phase == Phase.mdx) {
            _show(phase, 'YouTube gevonden. Het scherm wordt gekoppeld.');
          }
        },
        (screen) {
          if (generation != _generation || _lounge != null) return;
          unawaited(_bind(generation, screen));
        },
      );
      _failed(generation, SessionChanged());
    } catch (error) {
      _failed(generation, error);
    }
  }

  Future<void> _bind(int generation, String screen) async {
    try {
      _show(Phase.binding, 'Verbinding maken met YouTube Lounge.');
      final lounge = _lounge = loungeFactory(_clientId);
      final updates = await lounge.bind(screen);
      if (generation != _generation) return;
      _show(Phase.monitoring, 'Wachten op een expliciet skipsignaal.');
      _apply(updates);
      unawaited(_poll(generation, lounge));
    } catch (error) {
      _failed(generation, error);
    }
  }

  Future<void> _poll(int generation, LoungeLink lounge) async {
    try {
      final batch = await lounge.poll();
      if (generation != _generation) return;
      _failures = 0;
      _apply(batch);
      _nextPoll = Timer(const Duration(milliseconds: 350), () {
        if (generation == _generation) unawaited(_poll(generation, lounge));
      });
    } catch (error) {
      _failed(generation, error);
    }
  }

  void _apply(List<AdUpdate> updates) {
    if (updates.isEmpty) return;
    _clearOffer();
    _gate.update(updates);
    final last = updates.last;
    if (_settings.diagnosis) {
      for (final update in updates) {
        _record('Diagnose · ${update.description}');
      }
    }
    if (_sending) {
      _clearOffer();
      return;
    }
    final offer = _gate.current;
    if (offer == null) {
      _show(
        Phase.monitoring,
        last.enabled
            ? 'Skipsignaal al verwerkt of te kort na vorig verzoek.'
            : 'Overslaan is niet beschikbaar.',
      );
      return;
    }
    _expiry = Timer(SkipGate.lifetime, () {
      _clearOffer();
      _show(Phase.monitoring, 'Het skipsignaal is verlopen.');
    });
    _show(
      Phase.available,
      _settings.diagnosis
          ? 'Diagnose actief. Er wordt niets verzonden.'
          : 'YouTube biedt overslaan aan.',
    );
    if (_settings.automatic && !_settings.diagnosis) unawaited(skip(offer));
  }

  Future<void> skip(int offer) async {
    final lounge = _lounge;
    if (lounge == null ||
        _settings.diagnosis ||
        _sending ||
        !_gate.take(offer)) {
      return;
    }
    final generation = _generation;
    _expiry?.cancel();
    _sending = true;
    _show(Phase.sending, 'Het skipverzoek wordt verstuurd.');
    try {
      await lounge.skip();
      if (generation != _generation) return;
      _sending = false;
      _sent++;
      _show(
        Phase.sent,
        'HTTP 2xx ontvangen. Controleer het resultaat op de tv.',
      );
    } catch (error) {
      _failed(generation, error);
    }
  }

  void _failed(int generation, Object error) {
    if (generation != _generation) return;
    final stage = state.phase.label;
    _cancel();
    if (error is SessionChanged) _gate.reset();
    final reason = '$stage · ${safeReason(error)}';
    if (!recoverable(error)) {
      _show(Phase.error, reason);
      return;
    }
    final failures = ++_failures;
    final wait = failures >= 5
        ? const Duration(minutes: 1)
        : backoff(failures, _random);
    if (failures >= 5) _failures = 0;
    _show(
      Phase.retrying,
      '$reason Nieuwe poging over ${(wait.inMilliseconds / 1000).ceil()} s ($failures/5).',
    );
    _retry = Timer(wait, _connect);
  }

  void _record(String text) {
    final time = DateTime.now().toIso8601String().substring(11, 19);
    _log.insert(0, '$time  $text');
    if (_log.length > 40) _log.removeLast();
  }

  void _show(Phase phase, String detail) {
    if (phase != state.phase || state.detail != detail || _settings.diagnosis) {
      _record('${phase.label} · $detail');
    }
    state = Snapshot(
      phase: phase,
      detail: detail,
      sent: _sent,
      log: List.unmodifiable(_log),
      offer: phase == Phase.available && !_settings.diagnosis
          ? _gate.current
          : null,
    );
    emit(state);
  }

  void _clearOffer() {
    _expiry?.cancel();
    _gate.invalidate();
  }

  void _cancel() {
    _generation++;
    _sending = false;
    _clearOffer();
    _retry?.cancel();
    _nextPoll?.cancel();
    _lounge?.close();
    _lounge = null;
    _cast?.close();
    _cast = null;
  }

  void stop() {
    _cancel();
    _show(Phase.idle, 'Monitor gestopt. De verbindingen zijn gesloten.');
  }
}
