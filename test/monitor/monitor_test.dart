import 'package:castskip/lounge/command.dart';

import 'dart:async';
import 'dart:io';

import 'package:castskip/cast/receiver.dart';
import 'package:castskip/lounge/client.dart';
import 'package:castskip/lounge/events.dart';
import 'package:castskip/monitor/model.dart';
import 'package:castskip/monitor/monitor.dart';
import 'package:castskip/monitor/skip_gate.dart';
import 'package:flutter_test/flutter_test.dart';

class CastStub implements CastLink {
  final done = Completer<void>();
  double? volume;
  bool? mute;
  @override
  bool setVolume({double? level, bool? muted}) {
    volume = level;
    mute = muted;
    return !closed;
  }

  bool closed = false;
  @override
  Future<void> watch(
    String ip,
    void Function(Phase) phase,
    void Function(String) ready, {
    void Function(CastVolume?)? onVolume,
  }) {
    onVolume?.call((level: .4, muted: false));
    phase(Phase.mdx);
    ready('secret');
    return done.future;
  }

  @override
  void close() {
    closed = true;
  }
}

class LoungeStub implements LoungeLink {
  final command = Completer<void>();
  final response = Completer<List<AdUpdate>>();
  int commands = 0, polls = 0;
  bool closed = false;
  @override
  Future<List<AdUpdate>> bind(String screen) async => [];
  @override
  Future<List<AdUpdate>> poll() =>
      polls++ == 0 ? response.future : Completer<List<AdUpdate>>().future;
  @override
  Future<void> send(LoungeCommand command) {
    commands++;
    return this.command.future;
  }

  @override
  void close() {
    closed = true;
  }
}

const yes = AdUpdate(true, 'isSkipEnabled=true');
const no = AdUpdate(false, 'isSkipEnabled=false');
void main() {
  late List<CastStub> casts;
  late List<LoungeStub> sessions;
  late Monitor monitor;
  setUp(() {
    casts = [];
    sessions = [];
    monitor = Monitor(
      (s) {
        expectSync(s.log.join(), isNot(contains('secret')));
      },
      castFactory: () {
        casts.add(CastStub());
        return casts.last;
      },
      loungeFactory: (_) {
        sessions.add(LoungeStub());
        return sessions.last;
      },
    );
  });
  test('private IPv4 and safe restoration of settings', () {
    for (final ip in [
      '0.0.0.0',
      '+10.0.0.1',
      '10.00.0.1',
      '10.0.0.256',
      '8.8.8.8',
      '172.32.0.1',
      '127.0.0.1',
      '10.0.-1.2',
      '10.0.0.2:8009',
    ]) {
      expect(Settings.validIp(ip), isFalse);
    }
    const settings = Settings(
      ip: '172.31.0.7',
      theme: Appearance.dark,
      diagnosis: true,
    );
    expect(Settings.from(settings.toMap()).toMap(), settings.toMap());
    expect(Settings.from({'ip': 'oops', 'theme': 42}).ip, '10.0.0.2');
  });
  test('monotonic cooldown, offer token, expiry and dedup per ad', () {
    var now = Duration.zero;
    final gate = SkipGate(() => now)..update([yes, no]);
    expect(gate.current, isNull);
    gate.update([yes]);
    final first = gate.current!;
    gate.update([yes]);
    expect(gate.take(first), isFalse);
    expect(gate.take(gate.current!), isTrue);
    gate.update([no, yes]);
    expect(gate.current, isNull);
    now = const Duration(seconds: 6);
    gate.update([yes]);
    expect(gate.take(gate.current!), isTrue);
    now *= 2;
    gate.update([yes]);
    expect(gate.current, isNull);
    gate.update([no, yes]);
    final expired = gate.current!;
    now *= 2;
    expect(gate.take(expired), isFalse);
  });
  testWidgets('manual notification and UI compete for a single offer', (
    t,
  ) async {
    monitor.start(const Settings());
    sessions.single.response.complete([yes]);
    await t.pump();
    final offer = monitor.state.offer!;
    final first = monitor.skip(offer);
    await monitor.skip(offer);
    expect(sessions.single.commands, 1);
    expect(monitor.state.sent, 0);
    sessions.single.command.complete();
    await first;
    expect(monitor.state.sent, 1);
    expect(monitor.state.phase, Phase.sent);
    monitor.stop();
  });
  testWidgets('diagnosis blocks automatic and manual commands and expires', (
    t,
  ) async {
    monitor.start(const Settings(automatic: true, diagnosis: true));
    sessions.single.response.complete([yes]);
    await t.pump();
    await monitor.skip(1);
    expect(monitor.state.offer, isNull);
    expect(monitor.state.log.join(), contains('isSkipEnabled=true'));
    expect(sessions.single.commands, 0);
    await t.pump(const Duration(seconds: 6));
    expect(monitor.state.phase, Phase.monitoring);
    monitor.stop();
  });
  testWidgets('stop, changed IP and old responses never resurrect a session', (
    t,
  ) async {
    const original = Settings(automatic: true);
    monitor.start(original);
    monitor.start(original);
    await t.pump();
    expect(casts.length, 1);
    monitor.configure(original.copyWith(ip: '192.168.1.10'));
    sessions.first.response.complete([yes]);
    casts.first.done.complete();
    sessions.last.response.complete([yes]);
    await t.pump();
    expect(casts.first.closed && sessions.first.closed, isTrue);
    expect(sessions.first.commands, 0);
    expect(sessions.last.commands, 1);
    monitor.stop();
    sessions.last.command.complete();
    await t.pump(const Duration(minutes: 2));
    expect(casts.length, 2);
    expect(casts.last.closed && sessions.last.closed, isTrue);
    expect(monitor.state.phase, Phase.idle);
    expect(monitor.state.sent, 0);
  });
  testWidgets(
    'Cast session change closes poll and invalidates outstanding offer',
    (t) async {
      monitor.start(const Settings());
      sessions.single.response.complete([yes]);
      await t.pump();
      final id = monitor.state.offer!;
      casts.single.done.completeError(SessionChanged());
      await t.pump();
      await monitor.skip(id);
      expect(sessions.single.closed, isTrue);
      expect(sessions.single.commands, 0);
      await t.pump(const Duration(seconds: 3));
      expect(sessions.length, 2);
      monitor.stop();
    },
  );
  testWidgets(
    'reconnect discards old credentials and backs off after five errors',
    (t) async {
      monitor.start(const Settings());
      for (final code in [400, 404, 429, 500, 408]) {
        await t.pump();
        sessions.last.response.completeError(LoungeHttp(code));
        await t.pump();
        expect(monitor.state.phase, Phase.retrying);
        expect(sessions.last.closed, isTrue);
        if (code != 408) await t.pump(const Duration(seconds: 31));
      }
      await t.pump(const Duration(seconds: 35));
      expect(casts.length, 5);
      expect(monitor.state.detail, contains('5/5'));
      await t.pump(const Duration(seconds: 26));
      expect(casts.length, 6);
      sessions.last.response.completeError(HandshakeException('secret'));
      await t.pump();
      expect(monitor.state.phase, Phase.error);
      expect(monitor.state.running, isFalse);
    },
  );
}
