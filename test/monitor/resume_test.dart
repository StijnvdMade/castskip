import 'dart:async';

import 'package:castskip/lounge/command.dart';
import 'package:castskip/lounge/events.dart';
import 'package:castskip/monitor/model.dart';
import 'package:castskip/monitor/monitor.dart';
import 'package:castskip/monitor/playback.dart';
import 'package:flutter_test/flutter_test.dart';

import 'monitor_test.dart' show CastStub;
import 'playback_test.dart' show Session, active, content, end, id, other;

class DelayedSession extends Session {
  DelayedSession(super.initial);
  final waiting = Completer<void>();
  @override
  Future<void> send(LoungeCommand command) {
    commands.add(command);
    return commands.length == 1 ? waiting.future : Future.value();
  }
}

VideoUpdate sample(
  double? seconds, {
  int state = 1,
  double length = 900,
  bool list = true,
  String video = id,
  bool live = false,
}) => VideoUpdate({
  'videoId': video,
  'state': state,
  'duration': length,
  'currentTime': ?seconds,
  if (list) 'listId': 'PL_example',
  'currentIndex': 7,
  'isLive': live,
}, identified: true);

void main() {
  var now = Duration.zero;
  late Playback player;
  late Monitor monitor;
  late Session session;
  const auto = Settings(reload: true, attempts: 3);
  final offer = AdUpdate.read({'adState': 1, 'isSkipEnabled': true});
  setUp(() {
    now = Duration.zero;
    player = Playback(() => now);
    monitor = Monitor(
      (_) {},
      now: () => now,
      castFactory: CastStub.new,
      loungeFactory: (_) => session,
    );
  });
  void advance(int seconds) => now += Duration(seconds: seconds);
  Future<void> tick(WidgetTester t, int seconds) async {
    advance(seconds);
    await t.pump(Duration(seconds: seconds));
  }

  Future<bool> press(String key, [double? value]) => monitor.media({
    'key': key,
    'value': value,
    'revision': monitor.state.media?.revision,
  });

  test(
    'partial nowPlaying omits the time and ID without erasing a healthy clock',
    () {
      final cursor = EventCursor();
      player.apply([sample(305)]);
      advance(2);
      player.apply(
        cursor.accept(parseEvents('[[1,["nowPlaying",{"state":"1"}]]]')),
      );
      advance(1);
      player.apply([active]);
      advance(2);
      expect(player.takeReload(2)!.fields['_currentTime'], '308');
    },
  );

  test('all whole-second delays are accepted and existing preferences win', () {
    expect(const Settings().delay, 2);
    expect(Settings.from({}).delay, 2);
    for (var delay = 1; delay <= 30; delay++) {
      expect(Settings.from({'delay': delay}).delay, delay);
    }
    for (final delay in [0, 31, 2.1, '1']) {
      expect(Settings.from({'delay': delay}).delay, 2);
    }
  });

  test('0.8 seconds and an ad duration cannot replace a mid-roll position', () {
    for (final length in [15.0, 900.0]) {
      player = Playback(() => now)..apply([sample(405)]);
      advance(3);
      player.apply([
        sample(.8, length: length),
        AdUpdate.read({
          'adState': 1081,
          'currentTime': .8,
          'duration': 15,
          'contentVideoId': id,
        }),
      ]);
      advance(12);
      expect(player.duration, 900);
      expect(player.takeReload(12)!.fields['_currentTime'], '408');
    }
  });
  test(
    'cached times and missing times preserve projection but cannot refresh age',
    () {
      player.apply([sample(120)]);
      advance(2);
      player.apply([sample(null), sample(120)]);
      advance(2);
      player.apply([sample(120)]);
      expect(player.position, 124);
      advance(10);
      player.apply([sample(120)]);
      expect(player.position, isNull);
      player.apply([active]);
      advance(2);
      expect(player.takeReload(2), isNull);
    },
  );
  test('pause and buffering without timestamps freeze before ad detection', () {
    for (final state in [2, 3]) {
      player = Playback(() => now)..apply([sample(350)]);
      advance(3);
      player.apply([sample(null, state: state)]);
      advance(4);
      player.apply([active]);
      advance(30);
      expect(player.takeReload(30)!.fields['_currentTime'], '353');
    }
  });
  test('a genuine external rewind needs independent consistent samples', () {
    player.apply([sample(380), sample(.8), sample(1)]);
    expect(player.position, 380);
    advance(2);
    player.apply([sample(2.8)]);
    expect(player.position, 2.8);
    player.apply([active]);
    advance(2);
    expect(player.takeReload(2)!.fields['_currentTime'], '2');
  });
  test(
    'state 1081 freezes the content clock, ad zero cannot arm the timer',
    () {
      player.apply([
        sample(300),
        AdUpdate.read({'adState': 0}),
      ]);
      advance(4);
      expect(player.takeReload(1), isNull);
      player.apply([sample(.8, state: 1081, length: 15)]);
      advance(2);
      expect(player.takeReload(2)!.fields['_currentTime'], '304');
    },
  );
  test('paused, live, known-skippable and mismatched ad cannot automatically reload', () {
    for (final batch in <List<PlaybackUpdate>>[
      [
        sample(60),
        active,
        AdUpdate.read({'adState': 2}),
      ],
      [sample(60, live: true), active],
      [
        sample(60),
        AdUpdate.read({'adState': 1, 'isSkippable': true}),
      ],
      [
        sample(60),
        AdUpdate.read({'adState': 1, 'contentVideoId': other}),
      ],
      [sample(60), active, offer, active],
    ]) {
      player = Playback(() => now)..apply(batch);
      advance(2);
      expect(player.takeReload(2), isNull);
    }
  });
  test(
    'missing list requires a manual choice or a fresh empty-queue signal',
    () {
      player.apply([sample(87, list: false), active]);
      advance(2);
      expect(player.takeReload(2), isNull);
      final command = player.takeReload(0, manual: true)!;
      expect(command.fields, isNot(contains('_listId')));
      expect(command.fields['_currentIndex'], '7');
      player = Playback(() => now)
        ..apply([
          sample(87, list: false),
          const QueueUpdate(QueueEvent.availability, hasNext: false),
          active,
        ]);
      advance(2);
      expect(player.takeReload(2)!.fields['_currentTime'], '87');
    },
  );
  test('an active ad splits two suspicious samples on the content channel', () {
    player.apply([sample(405), sample(.8), active]);
    advance(2);
    player.apply([sample(2.8), active]);
    advance(2);
    expect(player.takeReload(2)!.fields['_currentTime'], '405');
  });

  test('an ad end cannot validate a single low sample for the next break', () {
    player.apply([sample(405), sample(.8), active]);
    advance(2);
    player.apply([end, sample(2.8), active]);
    advance(2);
    expect(player.takeReload(2), isNull);
  });

  test('a stale clock cannot turn a single low sample into a new target', () {
    player.apply([sample(405)]);
    advance(15);
    player.apply([sample(2.8), active]);
    advance(2);
    expect(player.takeReload(2), isNull);
  });

  test('a new ad invalidates the first recovery observation', () {
    player.apply([sample(445), active]);
    advance(2);
    player.takeReload(2);
    player.apply([end, sample(.8)]);
    advance(1);
    player.apply([active]);
    advance(1);
    player.apply([end, sample(2.8)]);
    expect(player.takeCorrection(), isNull);
    advance(2);
    player.apply([sample(4.8)]);
    expect(player.takeCorrection()!.fields['_newTime'], '445.0');
    expect(player.takeCorrection(), isNull);
  });
  test(
    'no correction after cancellation or without two fresh matching samples',
    () {
      for (final event in <PlaybackUpdate>[
        const QueueUpdate(QueueEvent.modified),
        sample(4, state: 2),
        sample(4, length: 15),
        sample(4, video: other),
        VideoUpdate({'videoId': id, 'listId': 'PL_changed'}, identified: true),
        VideoUpdate({'videoId': id, 'currentIndex': 8}, identified: true),
      ]) {
        player = Playback(() => now)..apply([sample(445), active]);
        advance(2);
        player.takeReload(2);
        player.apply([end, sample(2), sample(2.1)]);
        expect(player.takeCorrection(), isNull);
        advance(2);
        player.apply([event, sample(4)]);
        advance(2);
        player.apply([sample(6)]);
        expect(player.takeCorrection(), isNull);
      }
    },
  );
  testWidgets('manual reload uses the frozen target with automatic mode off', (
    t,
  ) async {
    session = Session([sample(255, list: false), active]);
    monitor.start(const Settings());
    await t.pump();
    await tick(t, 3);
    expect(session.controls, isEmpty);
    expect(await press('reload'), isTrue);
    expect(session.controls.single.fields['_currentTime'], '255');
    expect(await press('reload'), isFalse);
    session.events.add([end, sample(1, list: false)]);
    await t.pump();
    expect(session.controls, hasLength(1));
    await tick(t, 2);
    session.events.add([sample(3, list: false)]);
    await t.pump();
    expect(session.controls.last.action, Action.correct);
    monitor.stop();
  });
  testWidgets(
    'manual seek to zero cancels recovery and rejects the old timestamp',
    (t) async {
      session = Session([sample(255), active]);
      monitor.start(auto);
      await t.pump();
      await tick(t, 2);
      session.events.add([end, sample(1)]);
      await t.pump();
      expect(await press('seek', 0), isTrue);
      expect(session.controls.last.fields['_newTime'], '0.0');
      session.events.add([sample(255), sample(0)]);
      await tick(t, 1);
      expect(monitor.state.media!.seconds, 0);
      session.events.add([sample(2)]);
      await tick(t, 2);
      expect(session.controls.map((c) => c.action), [
        Action.reload,
        Action.remote,
      ]);
      monitor.stop();
    },
  );
  testWidgets(
    'monitor requests getNowPlaying every two seconds in the background',
    (t) async {
      session = Session([sample(135)]);
      monitor.start(const Settings());
      await t.pump();
      for (var i = 1; i <= 3; i++) {
        await tick(t, 2);
        expect(session.commands, hasLength(i));
      }
      expect(session.commands.every((c) => c.action == Action.refresh), isTrue);
      monitor.stop();
    },
  );
  testWidgets(
    'queued reload is invalidated by a new video while refresh is pending',
    (t) async {
      final delayed = DelayedSession([sample(135)]);
      session = delayed;
      monitor.start(const Settings());
      await t.pump();
      await tick(t, 2);
      expect(session.commands.single.action, Action.refresh);
      final pending = press('reload');
      session.events.add([sample(55, video: other)]);
      await t.pump();
      delayed.waiting.complete();
      expect(await pending, isFalse);
      expect(session.controls, isEmpty);
      monitor.stop();
    },
  );
  testWidgets(
    'fresh skip waits for the current command and supersedes reload',
    (t) async {
      final delayed = DelayedSession([sample(135)]);
      session = delayed;
      monitor.start(auto.copyWith(automatic: true));
      await t.pump();
      await tick(t, 2);
      session.events.add([active, offer]);
      await t.pump();
      expect(session.commands.single.action, Action.refresh);
      delayed.waiting.complete();
      await t.pump();
      await tick(t, 3);
      expect(session.controls.single.action, Action.skip);
      monitor.stop();
    },
  );
  testWidgets(
    'a timed-out reload is not replayed on reconnect even with quota left',
    (t) async {
      final delayed = DelayedSession([content(), active]);
      session = delayed;
      monitor.start(auto);
      await t.pump();
      await tick(t, 2);
      expect(session.controls.single.action, Action.reload);
      session = Session([content(), active]);
      delayed.waiting.completeError(TimeoutException('secret'));
      await t.pump();
      expect(monitor.state.phase, Phase.retrying);
      await tick(t, 4);
      await tick(t, 5);
      expect(session.controls, isEmpty);
      expect(monitor.state.log.join(), contains('uitkomst onbekend'));
      expect(monitor.state.log.join(), isNot(contains('secret')));
      monitor.stop();
    },
  );
}
