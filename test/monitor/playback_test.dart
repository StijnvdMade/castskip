import 'dart:async';
import 'dart:convert';

import 'package:castskip/lounge/client.dart';
import 'package:castskip/lounge/command.dart';
import 'package:castskip/lounge/events.dart';
import 'package:castskip/monitor/model.dart';
import 'package:castskip/monitor/monitor.dart';
import 'package:castskip/monitor/playback.dart';
import 'package:castskip/sponsor/sponsor_block.dart';
import 'package:flutter_test/flutter_test.dart';

import 'monitor_test.dart' show CastStub;

const id = 'abcDEF123_-';
const other = 'xyZ456-t_10';
const standard = Settings(reload: true);
const sponsor = Settings(sponsorBlock: true);
const segment = (start: 10.0, end: 22.25, category: SegmentCategory.sponsor);
final active = AdUpdate.read({'adState': '1', 'currentTime': 1});
final end = AdUpdate.read({'adState': '1082', 'isSkipEnabled': true});

VideoUpdate content({
  String video = id,
  int state = 1,
  double position = 12,
  bool live = false,
}) => VideoUpdate({
  'videoId': video,
  'state': '$state',
  'currentTime': '$position',
  'duration': 120,
  'listId': 'PL_Example',
  'currentIndex': '3',
  'isLive': live,
}, identified: true);

class Session implements LoungeLink {
  Session(this.initial);
  final List<PlaybackUpdate> initial;
  final commands = <LoungeCommand>[];
  final events = StreamController<List<PlaybackUpdate>>();
  late final stream = StreamIterator(events.stream);
  @override
  Future<List<PlaybackUpdate>> bind(String screen) async => initial;
  @override
  Future<List<PlaybackUpdate>> poll() async {
    if (await stream.moveNext()) return stream.current;
    throw LoungeEnded();
  }

  @override
  Future<void> send(LoungeCommand command) async {
    commands.add(command);
  }

  @override
  void close() {
    events.close();
  }
}

class Segments implements SegmentSource {
  final answer = Completer<List<Segment>>();
  bool closed = false;
  String? requested;
  @override
  Future<List<Segment>> fetch(
    String video,
    double duration,
    Set<SegmentCategory> categories,
  ) {
    requested = video;
    return answer.future;
  }

  @override
  void close() {
    closed = true;
  }
}

void main() {
  var now = Duration.zero;
  late Playback player;
  late List<Segments> sources;
  late Monitor monitor;
  late Session session;
  setUp(() {
    now = Duration.zero;
    player = Playback(() => now);
    sources = [];
    monitor = Monitor(
      (s) {
        expectSync(s.log.join(), isNot(contains(id)));
      },
      now: () => now,
      castFactory: CastStub.new,
      loungeFactory: (_) => session,
      segmentFactory: () {
        sources.add(Segments());
        return sources.last;
      },
    );
  });

  test('old preferences remain usable and unknown options are ignored', () {
    final old = Settings.from({'ip': '10.0.0.4', 'automatic': true});
    expect(old.ip, '10.0.0.4');
    expect(old.needsPlayback, isFalse);
    final next = Settings.from({
      ...old.toMap(),
      'delay': -1,
      'categories': ['music_offtopic', 'fake'],
      'sponsorBlock': true,
    });
    expect(next.categories, {SegmentCategory.musicOfftopic});
    expect(next.delay, 1);
    expect(Settings.from(next.toMap()).toMap(), next.toMap());
  });
  test('real event shape freezes content time, remembers list and counts delay once', () {
    final cursor = EventCursor();
    player.apply(
      cursor.accept(
        parseEvents(
          '[[1,["nowPlaying",{"videoId":"$id","state":"1","currentTime":"17.8","duration":"90","listId":"PL_x","index":"4"}]]]',
        ),
      ),
    );
    now = const Duration(seconds: 4);
    player.apply(
      cursor.accept(
        parseEvents(
          '[[2,["adPlaying",{"contentVideoId":"$id","currentTime":"0","adState":"1081"}]]]',
        ),
      ),
    );
    expect(player.takeReload(1), isNull);
    now += const Duration(seconds: 2);
    player.apply([active]);
    final command = player.takeReload(1)!;
    expect(command.body(5), {
      'count': '1',
      'req5__sc': 'setPlaylist',
      'req5_videoId': id,
      'req5_currentTime': '21',
      'req5_listId': 'PL_x',
      'req5_currentIndex': '4',
      'req5_audioOnly': 'false',
    });
    player.apply([active]);
    expect(player.takeReload(1), isNull);
    expect(
      LoungeCommand.reload(id, 8, null, null).body(1),
      isNot(contains('req1_listId')),
    );
  });
  test(
    'never act on unknown, ended, disabled, stale or mismatched content',
    () {
      for (final events in <List<PlaybackUpdate>>[
        [active],
        [content(video: 'oops'), active],
        [content(live: true), active],
        [content(position: 130), active],
        [content(), AdUpdate.read({})],
        [content(), active, end],
        [content(), active, content(video: other)],
        [
          content(),
          AdUpdate.read({'adState': '1', 'contentVideoId': other}),
        ],
        [
          content(),
          active,
          AdUpdate.read({'isSkipEnabled': true}),
        ],
        [
          content(),
          active,
          AdUpdate.read({'adState': 2}),
        ],
      ]) {
        player = Playback(() => now)..apply(events);
        now += const Duration(seconds: 2);
        expect(player.takeReload(1), isNull);
      }
      player.apply([content()]);
      now += const Duration(seconds: 31);
      player.apply([active]);
      now += const Duration(seconds: 1);
      expect(player.takeReload(1), isNull);
      expect(end.enabled, isFalse);
    },
  );
  test('30 s wait is measured from detection and never adds ad time', () {
    player.apply([content(), active]);
    now = const Duration(seconds: 30);
    expect(player.takeReload(30)!.fields['_currentTime'], '12');
  });
  test('unidentified duration change revokes old video and both actions', () {
    player.apply([
      content(),
      VideoUpdate({
        'duration': '74',
        'state': '1',
        'currentTime': '14',
      }, identified: false),
    ]);
    expect(player.video, isNull);
    expect(player.takeSegment([segment]), isNull);
    player.apply([active]);
    now += const Duration(seconds: 2);
    expect(player.takeReload(1), isNull);
    player.apply([content(video: other)]);
    expect(player.video, other);
    expect(player.position, 12);
  });
  test('rate changes adjust projection without refreshing stale samples', () {
    player.apply([content()]);
    now += const Duration(seconds: 5);
    player.apply([
      RateUpdate({'playbackSpeed': '1.5'}),
    ]);
    now += const Duration(seconds: 2);
    expect(player.position, 20);
    now += const Duration(seconds: 24);
    expect(player.needsRefresh, isTrue);
    expect(player.position, isNull);
    player.apply([active]);
    now += const Duration(seconds: 1);
    expect(player.takeReload(1), isNull);
  });
  testWidgets(
    'service restart respects remaining cooldown and cancels on stop',
    (t) async {
      session = Session([content(), active]);
      final service = Monitor(
        (_) {},
        now: () => now,
        castFactory: CastStub.new,
        loungeFactory: (_) => session,
        initialCooldowns: const [Duration(seconds: 24)],
      );
      service.start(standard);
      await t.pump();
      now += const Duration(seconds: 2);
      await t.pump(now);
      expect(session.commands, isEmpty);
      service.stop();
      now += const Duration(seconds: 23);
      await t.pump(const Duration(seconds: 23));
      expect(session.commands, isEmpty);
    },
  );
  test('SponsorBlock uses only hash prefix and matches segment, video, category and duration', () {
    final uri = SponsorBlock.endpoint(id, sponsor.categories);
    expect(uri.path, '/api/skipSegments/96614');
    expect(uri.toString(), isNot(contains(id)));
    expect(uri.queryParameters['categories'], '["sponsor"]');
    final valid = {
      'category': 'sponsor',
      'actionType': 'skip',
      'segment': [10, 22.25],
      'videoDuration': 120,
    };
    final body = jsonEncode([
      {
        'videoID': other,
        'segments': [valid],
      },
      {
        'videoID': id,
        'segments': [
          valid,
          {...valid, 'actionType': 'mute'},
          {...valid, 'category': 'intro'},
          {
            ...valid,
            'segment': [-1, 3],
          },
          {
            ...valid,
            'segment': [11, 10],
          },
          {
            ...valid,
            'segment': [4, 121],
          },
          {...valid, 'videoDuration': 160},
        ],
      },
    ]);
    expect(SponsorBlock.parse(body, id, 120, sponsor.categories), [segment]);
    expect(
      () => SponsorBlock.parse('{}', id, 120, sponsor.categories),
      throwsFormatException,
    );
  });
  test(
    'SponsorBlock requires active, fresh, seekable playback outside an ad',
    () {
      for (final event in [
        content(state: 2),
        content(live: true),
        content(position: 23),
        content(position: 1),
      ]) {
        player = Playback(() => now)..apply([event]);
        expect(player.takeSegment([segment]), isNull);
      }
      player = Playback(() => now)..apply([content(), active]);
      expect(player.takeSegment([segment]), isNull);
      player.apply([content()]);
      now += const Duration(seconds: 35);
      expect(player.takeSegment([segment]), isNull);
    },
  );
  testWidgets('changing delay during a break, one per minute and per break', (
    t,
  ) async {
    session = Session([content(), active]);
    monitor.start(standard.copyWith(delay: 10));
    await t.pump();
    now = const Duration(seconds: 2);
    await t.pump(now);
    expect(session.commands, isEmpty);
    monitor.configure(standard);
    await t.pump();
    expect(session.commands.single.action, Action.reload);
    expect(monitor.state.reloads, 1);
    session.events.add([end, content(), active]);
    await t.pump();
    now += const Duration(seconds: 4);
    await t.pump(const Duration(seconds: 4));
    expect(session.commands.length, 1);
    now += const Duration(seconds: 60);
    await t.pump(const Duration(seconds: 60));
    expect(session.commands.length, 1);
    session.events.add([end, content(), active]);
    await t.pump();
    now += const Duration(seconds: 1);
    await t.pump(const Duration(seconds: 1));
    expect(session.commands.length, 2);
    monitor.stop();
  });
  testWidgets('skipAd has priority and diagnosis never sends or fetches', (
    t,
  ) async {
    session = Session([
      content(),
      active,
      AdUpdate.read({'isSkipEnabled': 'TRUE'}),
    ]);
    monitor.start(standard.copyWith(automatic: true));
    await t.pump();
    now = const Duration(seconds: 5);
    await t.pump(now);
    expect(session.commands.single.action, Action.skip);
    monitor.stop();
    session = Session([content(), active]);
    monitor.start(
      standard.copyWith(diagnosis: true, sponsorBlock: true, automatic: true),
    );
    await t.pump();
    now += const Duration(seconds: 5);
    await t.pump(now);
    expect(sources, isEmpty);
    expect(session.commands, isEmpty);
    monitor.stop();
  });
  testWidgets(
    'fresh segment seeks once with Lounge, status query does not count',
    (t) async {
      session = Session([content()]);
      monitor.start(sponsor);
      await t.pump();
      expect(sources.single.requested, id);
      sources.single.answer.complete([segment]);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(session.commands.first.body(1), {
        'count': '1',
        'req1__sc': 'seekTo',
        'req1_newTime': '22.25',
      });
      await t.pump(const Duration(seconds: 1));
      expect(session.commands.last.action, Action.refresh);
      expect(monitor.state.seeks, 1);
      expect(monitor.state.sent, 1);
      session.events.add([content()]);
      await t.pump();
      await t.pump(const Duration(seconds: 2));
      expect(monitor.state.seeks, 1);
      monitor.stop();
    },
  );
  testWidgets('late segment response after video change and Stop cannot seek', (
    t,
  ) async {
    session = Session([content()]);
    monitor.start(sponsor);
    await t.pump();
    session.events.add([content(video: other)]);
    await t.pump();
    expect(sources.first.closed, isTrue);
    expect(sources.last.requested, other);
    sources.first.answer.complete([segment]);
    await t.pump(const Duration(seconds: 2));
    expect(session.commands, isEmpty);
    monitor.stop();
    expect(sources.last.closed, isTrue);
    sources.last.answer.complete([segment]);
    await t.pump(const Duration(seconds: 2));
    expect(session.commands, isEmpty);
  });
  testWidgets(
    'SponsorBlock failure stays local, disabling reload cancels timer',
    (t) async {
      session = Session([content(), active]);
      monitor.start(standard.copyWith(sponsorBlock: true));
      await t.pump();
      sources.single.answer.completeError(StateError(id));
      await t.pump();
      expect(
        monitor.state.log.join(),
        contains('SponsorBlock niet bereikbaar'),
      );
      monitor.configure(const Settings());
      now = const Duration(seconds: 5);
      await t.pump(now);
      expect(session.commands, isEmpty);
      expect(monitor.state.running, isTrue);
      monitor.stop();
    },
  );
  test('retry preferences migrate, persist and reject invalid values', () {
    expect(Settings.from({}).attempts, 1);
    expect(Settings.from(standard.copyWith(attempts: 3).toMap()).attempts, 3);
    for (final value in [-1, 0, 6, '3', null]) {
      expect(Settings.from({'attempts': value}).attempts, 1);
    }
  });

  test('first ad survives buffering, partial skip data and metadata', () {
    player.apply([content(position: 60)]);
    now = const Duration(seconds: 6);
    player.apply([
      VideoUpdate({'state': '3'}, identified: false),
      AdUpdate.read({'adState': '3'}),
      AdUpdate.read({
        'contentVideoId': id,
        'currentTime': '0',
      }, adPlaying: true),
      AdUpdate.read({'isSkipEnabled': false}),
      VideoUpdate({'videoId': id}, identified: true),
    ]);
    expect(player.takeReload(1), isNull);
    now += const Duration(seconds: 1);
    expect(player.takeReload(1)!.fields['_currentTime'], '66');
    expect(player.takeReload(1), isNull);
  });

  test('first pre-roll requires a reported content position, even at zero', () {
    player.apply([content(state: 5, position: 0), active]);
    now += const Duration(seconds: 1);
    expect(player.takeReload(1)!.fields['_currentTime'], '0');
    player = Playback(() => now);
    player.apply([
      AdUpdate.read({'contentVideoId': id, 'adState': 1, 'currentTime': 10}),
    ]);
    now += const Duration(seconds: 1);
    expect(player.takeReload(1), isNull);
  });

  test(
    'three attempts need new active signals, preserve time and stop at limit',
    () {
      player.apply([content(position: 65), active]);
      now += const Duration(seconds: 1);
      expect(player.takeReload(1, limit: 3)!.fields['_currentTime'], '65');
      now += const Duration(seconds: 4);
      expect(player.takeReload(1, limit: 3), isNull);
      player.apply([active]);
      expect(player.takeReload(1, limit: 3)!.fields['_currentTime'], '65');
      now += const Duration(seconds: 1);
      player.apply([active]);
      expect(player.takeReload(1, limit: 3), isNull);
      now += const Duration(seconds: 2);
      expect(player.takeReload(1, limit: 3)!.fields['_currentTime'], '65');
      now += const Duration(seconds: 4);
      player.apply([active]);
      expect(player.takeReload(1, limit: 3), isNull);
      expect(player.attempts, 3);
    },
  );

  test('a skip offer supersedes retries even after an earlier reload', () {
    player.apply([content(), active]);
    now += const Duration(seconds: 1);
    expect(player.takeReload(1, limit: 3), isNotNull);
    now += const Duration(seconds: 4);
    player.apply([
      AdUpdate.read({'isSkipEnabled': true}),
      active,
    ]);
    expect(player.takeReload(1, limit: 3), isNull);
  });

  testWidgets('reloads obey rolling minute quota across different breaks', (
    t,
  ) async {
    session = Session([content(), active]);
    monitor.start(standard.copyWith(attempts: 3));
    await t.pump();
    for (var i = 0; i < 4; i++) {
      now += const Duration(seconds: 1);
      await t.pump(const Duration(seconds: 1));
      expect(monitor.state.reloads, i < 3 ? i + 1 : 3);
      now += const Duration(seconds: 3);
      session.events.add([end, content(), active]);
      await t.pump(const Duration(milliseconds: 400));
    }
    monitor.stop();
  });

  testWidgets(
    'a verified early resume triggers one correction outside skip totals',
    (t) async {
      session = Session([content(position: 65), active]);
      monitor.start(standard);
      await t.pump();
      now += const Duration(seconds: 1);
      await t.pump(now);
      expect(session.commands.single.action, Action.reload);
      session.events.add([end, content(position: 58)]);
      await t.pump();
      expect(session.commands.last.action, Action.correct);
      expect(session.commands.last.fields['_newTime'], '65.0');
      expect(monitor.state.sent, 1);
      expect(monitor.state.seeks, 0);
      session.events.add([content(position: 58)]);
      await t.pump(const Duration(seconds: 1));
      expect(
        session.commands.where((c) => c.action == Action.correct),
        hasLength(1),
      );
      monitor.stop();
    },
  );

  test('no forced jump with a changed ID, paused, anonymous, late or distant position', () {
    for (final update in [
      content(video: other, position: 58),
      content(position: 58, state: 2),
      content(position: 30),
      content(position: 64),
      content(position: 70),
      VideoUpdate({
        'state': '1',
        'currentTime': 58,
        'duration': 120,
      }, identified: false),
    ]) {
      player = Playback(() => now)..apply([content(position: 65), active]);
      now += const Duration(seconds: 1);
      player.takeReload(1);
      player.apply([update]);
      expect(player.takeCorrection(), isNull);
    }
    now += const Duration(seconds: 16);
    player.apply([content(position: 58)]);
    expect(player.takeCorrection(), isNull);
  });

  testWidgets(
    'manual commands require the matching video and are excluded from skip totals',
    (t) async {
      session = Session([content()]);
      monitor.start(const Settings());
      await t.pump();
      final rev = monitor.state.media!.revision;
      Future<bool> send(String key, [Object? value]) =>
          monitor.media({'key': key, 'value': value, 'revision': rev});
      for (final value in [-2, 120, '1', double.nan, double.infinity]) {
        expect(await send('seek', value), isFalse);
      }
      expect(await send('seek', 20.5), isTrue);
      expect(session.commands.single.fields, {
        '__sc': 'seekTo',
        '_newTime': '20.5',
      });
      for (final key in ['play', 'pause', 'previous', 'next']) {
        session.events.add([content(state: key == 'play' ? 2 : 1)]);
        await t.pump(const Duration(milliseconds: 400));
        expect(await send(key), isTrue);
        expect(session.commands.last.fields['__sc'], key);
      }
      expect(monitor.state.sent, 0);
      session.events.add([content(video: other)]);
      await t.pump(const Duration(milliseconds: 400));
      expect(await send('pause'), isFalse);
      expect(await send('volume', .4), isFalse);
      monitor.stop();
    },
  );

  testWidgets(
    'volume and mute go to Cast only, diagnosis blocks all controls',
    (t) async {
      session = Session([content()]);
      final cast = CastStub();
      final service = Monitor(
        (_) {},
        castFactory: () => cast,
        loungeFactory: (_) => session,
      );
      service.start(const Settings());
      await t.pump();
      Future<bool> send(String key, Object? value) => service.media({
        'key': key,
        'value': value,
        'revision': service.state.media?.revision,
      });
      expect(await send('volume', 2), isFalse);
      expect(await send('volume', .7), isTrue);
      expect(cast.volume, .7);
      expect(await send('mute', true), isTrue);
      expect(cast.mute, isTrue);
      session.events.add([active]);
      await t.pump();
      expect(await send('seek', 40), isFalse);
      service.configure(const Settings(diagnosis: true));
      expect(await send('mute', false), isFalse);
      expect(await send('volume', .4), isFalse);
      service.visible(true);
      await t.pump(const Duration(seconds: 10));
      expect(session.commands, isEmpty);
      service.stop();
    },
  );

  testWidgets(
    'visible manual controls request state and stop polling when hidden',
    (t) async {
      session = Session([]);
      monitor.start(const Settings());
      await t.pump();
      expect(session.commands, isEmpty);
      monitor.visible(true);
      await t.pump();
      expect(session.commands.single.action, Action.refresh);
      monitor.visible(false);
      now += const Duration(minutes: 1);
      await t.pump(now);
      expect(session.commands, hasLength(1));
      monitor.stop();
    },
  );
}
