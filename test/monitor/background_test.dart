import 'dart:async';
import 'dart:io';

import 'package:castskip/lounge/client.dart';
import 'package:castskip/lounge/command.dart';
import 'package:castskip/lounge/events.dart';
import 'package:castskip/monitor/model.dart';
import 'package:castskip/monitor/monitor.dart';
import 'package:flutter_test/flutter_test.dart';

import 'features_test.dart' show Titles;
import 'monitor_test.dart' show CastStub;
import 'playback_test.dart' show Session, Segments, segment, active, content;

class PollSession extends Session {
  PollSession(super.initial);
  bool closed = false;
  bool failRefresh = false;
  @override
  Future<void> send(LoungeCommand command) async {
    await super.send(command);
    if (failRefresh && command.action == Action.refresh) {
      throw TimeoutException('secret');
    }
  }

  final polls = <Completer<List<PlaybackUpdate>>>[];

  @override
  Future<List<PlaybackUpdate>> poll() {
    final poll = Completer<List<PlaybackUpdate>>();
    polls.add(poll);
    return poll.future;
  }

  @override
  void close() {
    closed = true;
    super.close();
  }
}

void main() {
  var now = Duration.zero;
  late Monitor monitor;
  late List<CastStub> casts;
  late List<PollSession> sessions;
  late List<Segments> segments;
  late List<PlaybackUpdate> initial;
  setUp(() {
    now = Duration.zero;
    casts = [];
    sessions = [];
    segments = [];
    initial = [content(position: 9)];
    monitor = Monitor(
      (_) {},
      now: () => now,
      titleFactory: Titles.new,
      castFactory: () => (casts..add(CastStub())).last,
      loungeFactory: (_) => (sessions..add(PollSession(initial))).last,
      segmentFactory: () => (segments..add(Segments())).last,
    );
  });

  Future<void> wait(WidgetTester t, int ms) async {
    final delta = Duration(milliseconds: ms);
    now += delta;
    await t.pump(delta);
  }

  testWidgets(
    'isolated status timeouts are tolerated but two in succession reconnect',
    (t) async {
      monitor.start(const Settings());
      await t.pump();
      final session = sessions.single;
      for (final failed in [true, false, true]) {
        session.failRefresh = failed;
        await wait(t, 2000);
        expect(session.closed, isFalse);
        expect(monitor.state.phase, Phase.monitoring);
      }
      await wait(t, 2000);
      expect(monitor.state.phase, Phase.retrying);
      expect(monitor.state.detail, contains('Afspeelstatus · achtergrond'));
      expect(monitor.state.log.join(), isNot(contains('secret')));
      expect(session.closed, isTrue);
      monitor.stop();
    },
  );

  testWidgets(
    'a failed long poll retains the hidden session and loaded segments',
    (t) async {
      monitor.start(const Settings(sponsorBlock: true));
      await t.pump();
      monitor.visible(true);
      monitor.visible(false);
      segments.single.answer.complete([segment]);
      final session = sessions.single;
      session.polls.single.completeError(TimeoutException('secret'));
      await t.pump();
      expect(session.closed, isFalse);
      expect(monitor.state.log.join(), contains('Lounge-poll · achtergrond'));
      expect(monitor.state.log.join(), isNot(contains('secret')));
      await wait(t, 1000);
      expect(session.polls, hasLength(2));
      session.polls.last.complete([content(position: 12)]);
      await t.pump();
      expect(session.controls.single.action, Action.seek);
      expect(casts.single.closed, isFalse);
      expect(segments, hasLength(1));
      expect(monitor.state.seeks, 1);
      monitor.stop();
    },
  );

  testWidgets(
    'hidden reload preserves the frozen position over a read interruption',
    (t) async {
      initial = [content(position: 74), active];
      monitor.start(const Settings(reload: true));
      await t.pump();
      sessions.single.polls.single.completeError(const HttpException('secret'));
      await t.pump();
      await wait(t, 1000);
      sessions.single.polls.last.complete([active]);
      await t.pump();
      await wait(t, 1000);
      expect(sessions.single.controls.single.fields['_currentTime'], '74');
      expect(monitor.state.reloads, 1);
      monitor.stop();
    },
  );

  testWidgets(
    'a second broken poll rebinds, connectivity callback wakes one retry',
    (t) async {
      monitor.start(const Settings());
      await t.pump();
      final session = sessions.single;
      session.polls.single.completeError(const SocketException('secret'));
      await t.pump();
      await wait(t, 1000);
      session.polls.last.completeError(TimeoutException('secret'));
      await t.pump();
      expect(session.closed, isTrue);
      expect(monitor.state.phase, Phase.retrying);
      expect(monitor.state.detail, contains('Lounge-poll · achtergrond'));
      monitor.networkRestored();
      monitor.networkRestored();
      await t.pump();
      await wait(t, 5000);
      expect(casts, hasLength(2));
      expect(sessions, hasLength(2));
      expect(monitor.state.phase, Phase.monitoring);
      monitor.stop();
      monitor.networkRestored();
      await wait(t, 60000);
      expect(casts, hasLength(2));
      expect(monitor.state.phase, Phase.idle);
    },
  );

  testWidgets('network callbacks respect HTTP backoff and permanent failures', (
    t,
  ) async {
    monitor.start(const Settings());
    await t.pump();
    sessions.single.polls.single.completeError(LoungeHttp(429));
    await t.pump();
    monitor.networkRestored();
    await wait(t, 1000);
    expect(casts, hasLength(1));
    await wait(t, 2000);
    expect(casts, hasLength(2));
    sessions.last.polls.single.completeError(HandshakeException('secret'));
    await t.pump();
    monitor.networkRestored();
    await wait(t, 60000);
    expect(monitor.state.phase, Phase.error);
    expect(casts, hasLength(2));
    monitor.stop();
  });

  testWidgets(
    'Stop cancels a pending repeat poll and keeps the monitor stopped',
    (t) async {
      monitor.start(const Settings());
      await t.pump();
      sessions.single.polls.single.completeError(TimeoutException('secret'));
      await t.pump();
      monitor.stop();
      await wait(t, 5000);
      expect(sessions.single.polls, hasLength(1));
      expect(sessions.single.closed, isTrue);
    },
  );

  testWidgets(
    'SponsorBlock retries once for the current video after wifi returns',
    (t) async {
      monitor.start(const Settings(sponsorBlock: true));
      await t.pump();
      segments.single.answer.completeError(const SocketException('secret'));
      await t.pump();
      monitor.networkRestored();
      monitor.networkRestored();
      expect(segments, hasLength(2));
      segments.last.answer.complete([segment]);
      await t.pump();
      await wait(t, 1500);
      expect(sessions.single.controls.single.action, Action.seek);
      await wait(t, 16000);
      expect(segments, hasLength(2));
      expect(monitor.state.log.join(), isNot(contains('secret')));
      monitor.stop();
    },
  );

  testWidgets(
    'a failed segment request has one bounded retry with no callback',
    (t) async {
      monitor.start(const Settings(sponsorBlock: true));
      await t.pump();
      segments.single.answer.completeError(TimeoutException('error'));
      await t.pump();
      await wait(t, 15000);
      expect(segments, hasLength(2));
      segments.last.answer.completeError(TimeoutException('error'));
      await t.pump();
      await wait(t, 30000);
      monitor.networkRestored();
      expect(segments, hasLength(2));
      monitor.stop();
    },
  );

  testWidgets('diagnosis cancels a pending SponsorBlock retry', (t) async {
    monitor.start(const Settings(sponsorBlock: true));
    await t.pump();
    segments.single.answer.completeError(TimeoutException('error'));
    await t.pump();
    monitor.configure(const Settings(sponsorBlock: true, diagnosis: true));
    monitor.networkRestored();
    await wait(t, 20000);
    expect(segments, hasLength(1));
    expect(sessions.single.commands, isEmpty);
    monitor.stop();
  });
}
