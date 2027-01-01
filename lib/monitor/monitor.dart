import 'dart:async';
import 'dart:math';

import '../cast/receiver.dart';
import '../lounge/client.dart';
import '../lounge/events.dart';
import '../lounge/command.dart';
import '../lounge/title.dart';
import '../sponsor/sponsor_block.dart';
import 'automation.dart';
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
    this.segmentFactory = SponsorBlock.new,
    this.titleFactory = YouTubeTitle.new,
    this.onReload,
    List<Duration> initialCooldowns = const [],
    Duration Function()? now,
    Random? random,
  }) : _gate = SkipGate(now ?? _clock()),
       _random = random ?? Random() {
    final start = _gate.now();
    for (final duration in initialCooldowns) {
      if (duration > Duration.zero && duration <= const Duration(minutes: 1)) {
        _deadlines.add(start + duration);
      }
    }
  }
  final SegmentSource Function() segmentFactory;
  final TitleSource Function() titleFactory;
  final void Function()? onReload;
  final _deadlines = <Duration>[];
  bool get _reloadAllowed {
    final current = _gate.now();
    _deadlines.removeWhere((deadline) => deadline <= current);
    return _deadlines.length < _settings.attempts &&
        !_deadlines.any(
          (deadline) => deadline - current > const Duration(seconds: 57),
        );
  }

  bool _visible = false;
  CastVolume? _volume;
  int _revision = Random.secure().nextInt(1 << 30);
  MediaStatus? get _media {
    final playback = _automation?.playback;
    return playback?.status(_revision + playback.revision, _volume);
  }

  void visible(bool value) {
    _visible = value;
    final automation = _automation;
    if (automation == null) return;
    automation.visible = value;
    automation.sync(_settings);
    if (value) _publish(state.phase, state.detail);
  }

  Future<bool> media(Map request) async {
    final current = _media;
    final key = MediaKey.values
        .where((k) => k.name == request['key'])
        .firstOrNull;
    if (current == null ||
        !_settings.fullControls ||
        key == null ||
        request['revision'] != current.revision ||
        _cast == null) {
      return false;
    }
    final input = request['value'];
    final value = input is num && input.isFinite ? input.toDouble() : null;
    if (key == MediaKey.volume || key == MediaKey.mute) {
      if (current.volume == null) return false;
      if (key == MediaKey.mute) {
        return input is bool && _cast!.setVolume(muted: input);
      }
      return value != null &&
          value >= 0 &&
          value <= 1 &&
          _cast!.setVolume(level: value);
    }
    if (current.ad ||
        !current.hasVideo ||
        _sending ||
        _refreshing ||
        _gate.current != null) {
      return false;
    }
    final LoungeCommand command;
    if (key == MediaKey.seek) {
      if (!current.canSeek ||
          value == null ||
          value < 0 ||
          value >= current.duration!) {
        return false;
      }
      command = LoungeCommand.seek(value, action: Action.remote);
    } else {
      if ((key == MediaKey.play && current.playing != false) ||
          (key == MediaKey.pause && current.playing != true)) {
        return false;
      }
      command = LoungeCommand.transport(key);
    }
    _automation!.playback.manualChange();
    await _send(command);
    return true;
  }

  Automation? _automation;
  bool _refreshing = false;
  int? _waitingSkip;
  int _reloads = 0, _seeks = 0;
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
    _failures = _sent = _seeks = _reloads = 0;
    _gate.reset();
    _connect();
  }

  void configure(Settings settings) {
    if (state.running && settings.ip != _settings.ip) {
      start(settings);
      return;
    }
    final changed =
        settings.sponsorOnly != _settings.sponsorOnly ||
        settings.diagnosis != _settings.diagnosis ||
        settings.automatic != _settings.automatic;
    _settings = settings;
    if (!settings.fullControls) _waitingSkip = null;
    if (changed && _automation != null) {
      _clearOffer();
      _show(Phase.monitoring, _monitorMessage);
    }
    _automation?.sync(settings);
  }

  String get _monitorMessage => _settings.sponsorOnly
      ? 'Alleen SponsorBlock is actief.'
      : 'Wachten op een expliciet skipsignaal.';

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
        onVolume: (volume) {
          if (generation != _generation) return;
          _volume = volume;
          if (_automation != null) _publish(state.phase, state.detail);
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
      _automation = Automation(
        now: _gate.now,
        source: segmentFactory,
        titleSource: titleFactory,
        publish: () => _publish(state.phase, state.detail),
        send: (command) => unawaited(_send(command)),
        log: (line) {
          _record(line);
          if (_settings.sponsorOnly &&
              line.startsWith('SponsorBlock') &&
              !_sending) {
            _publish(Phase.monitoring, line);
          } else {
            _publish(state.phase, state.detail);
          }
        },
        busy: () => _sending || _refreshing || _gate.current != null,
        reloadAllowed: () => _reloadAllowed,
      )..visible = _visible;
      _show(Phase.monitoring, _monitorMessage);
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
      if (batch.isNotEmpty) _apply(batch);
      _nextPoll = Timer(const Duration(milliseconds: 350), () {
        if (generation == _generation) unawaited(_poll(generation, lounge));
      });
    } catch (error) {
      _failed(generation, error);
    }
  }

  void _apply(List<PlaybackUpdate> batch) {
    final automation = _automation!;
    final wasInBreak = automation.playback.inBreak;
    final updates = automation.playback.apply(
      batch,
      autoplay: _settings.autoplayEnabled,
    );
    if (_settings.reloadEnabled &&
        !wasInBreak &&
        automation.playback.missingReloadPosition) {
      _record('Geen herlading · geen betrouwbare videopositie.');
    }
    if (!_settings.sponsorOnly) _offers(updates);
    if ((_settings.sponsorOnly || updates.isEmpty) && batch.isNotEmpty) {
      _publish(state.phase, state.detail);
    }
    automation.sync(_settings);
  }

  void _offers(List<AdUpdate> updates) {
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
    if (_lounge == null ||
        !_settings.fullControls ||
        _sending ||
        offer != _gate.current) {
      return;
    }
    if (_refreshing) {
      _waitingSkip = offer;
      return;
    }
    if (_gate.take(offer)) await _send(const LoungeCommand.skip());
  }

  Future<void> _send(LoungeCommand command) async {
    final lounge = _lounge;
    if (lounge == null || _settings.diagnosis || _sending || _refreshing) {
      return;
    }
    final generation = _generation;
    final kind = command.action;
    if (_settings.sponsorOnly &&
        kind != Action.seek &&
        kind != Action.refresh) {
      return;
    }
    if (kind == Action.append && !_settings.autoplayEnabled) return;
    final label = switch (kind) {
      Action.append => 'Autoplay-verzoek',
      Action.reload => 'Herlaadverzoek',
      Action.seek => 'SponsorBlock-verzoek',
      Action.skip => 'Skipverzoek',
      Action.refresh => 'Afspeelstatus',
      Action.correct => 'Hervatcorrectie',
      Action.remote => 'Mediabediening',
    };
    if (kind == Action.refresh) {
      _refreshing = true;
    } else {
      _clearOffer();
      _sending = true;
      if (kind == Action.reload) {
        _deadlines.add(_gate.now() + const Duration(minutes: 1));
        onReload?.call();
      }
      _show(Phase.sending, '$label wordt verstuurd.');
    }
    try {
      await lounge.send(command);
      if (generation != _generation) return;
      if (kind == Action.refresh) {
        _refreshing = false;
        final offer = _waitingSkip;
        _waitingSkip = null;
        if (offer != null) await skip(offer);
        return;
      }
      _sending = false;
      if (kind == Action.skip || kind == Action.reload || kind == Action.seek) {
        _sent++;
      }
      if (kind == Action.reload) _reloads++;
      if (kind == Action.seek) _seeks++;
      _show(Phase.sent, '$label verzonden (HTTP 2xx). Controleer de tv.');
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
    _publish(phase, detail);
  }

  void _publish(Phase phase, String detail) {
    state = Snapshot(
      phase: phase,
      detail: detail,
      sent: _sent,
      reloads: _reloads,
      seeks: _seeks,
      media: _media,
      log: List.unmodifiable(_log),
      offer: phase == Phase.available && _settings.fullControls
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
    _revision += (_automation?.playback.revision ?? 0) + 1;
    _volume = null;
    _automation?.close();
    _automation = null;
    _refreshing = false;
    _waitingSkip = null;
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
