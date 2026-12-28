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
        initialCooldown: const Duration(seconds: 24),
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
}
