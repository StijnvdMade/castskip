import 'dart:async';
import 'dart:convert';

import 'package:castskip/lounge/command.dart';
import 'package:castskip/lounge/events.dart';
import 'package:castskip/lounge/title.dart';
import 'package:castskip/monitor/model.dart';
import 'package:castskip/monitor/monitor.dart';
import 'package:castskip/monitor/playback.dart';
import 'package:flutter_test/flutter_test.dart';

import 'monitor_test.dart' show CastStub;
import 'playback_test.dart'
    show Session, Segments, content, active, end, id, other, segment;

class Titles implements TitleSource {
  final answer = Completer<String?>();
  bool closed = false;
  @override
  Future<String?> fetch(String video) => answer.future;
  @override
  void close() => closed = true;
}

void main() {
  var now = Duration.zero;
  late Playback player;
  late Monitor monitor;
  late Session session;
  late List<Titles> titles;
  late List<Segments> segments;
  const only = Settings(
    sponsorOnly: true,
    reload: true,
    autoplay: true,
    automatic: true,
  );
  const autoplay = Settings(autoplay: true);
  const empty = QueueUpdate(QueueEvent.availability, hasNext: false);
  const suggestion = QueueUpdate(QueueEvent.suggestion, suggestion: other);
  final yes = AdUpdate.read({'adState': 1, 'isSkipEnabled': true});
  setUp(() {
    now = Duration.zero;
    player = Playback(() => now);
    titles = [];
    segments = [];
    monitor = Monitor(
      (_) {},
      now: () => now,
      castFactory: CastStub.new,
      loungeFactory: (_) => session,
      titleFactory: () {
        titles.add(Titles());
        return titles.last;
      },
      segmentFactory: () {
        segments.add(Segments());
        return segments.last;
      },
    );
  });

  void reload() {
    player.apply([content(position: 94), active]);
    now += const Duration(seconds: 1);
    expect(player.takeReload(1)!.fields['_currentTime'], '94');
  }

  test('restore original time once after a full restart and transient empty statuses', () {
    reload();
    player.apply([
      end,
      VideoUpdate({
        'state': -1,
        'currentTime': 0,
        'duration': 0,
      }, identified: true),
      VideoUpdate({'state': 0}, identified: false),
      content(state: 3, position: 0),
      VideoUpdate({
        'state': 1,
        'currentTime': 0,
        'duration': 120,
      }, identified: false),
    ]);
    expect(player.takeCorrection(), isNull);
    now += const Duration(seconds: 18);
    expect(player.recovering, isTrue);
    player.apply([content(position: 3)]);
    expect(player.takeCorrection(), isNull);
    now += const Duration(seconds: 2);
    player.apply([content(position: 5)]);
    final command = player.takeCorrection()!;
    expect(command.action, Action.correct);
    expect(command.body(2), {
      'count': '1',
      'ofs': '2',
      'req0__sc': 'seekTo',
      'req0_newTime': '94.0',
    });
    player.apply([content(position: 2)]);
    expect(player.takeCorrection(), isNull);
  });

  test('new ad immediately after restart never overwrites original target', () {
    reload();
    player.apply([content(position: 0), active]);
    now += const Duration(seconds: 4);
    expect(player.takeReload(1), isNull);
    player.apply([end, content(position: 0)]);
    expect(player.takeCorrection(), isNull);
    now += const Duration(seconds: 1);
    player.apply([content(position: 1)]);
    expect(player.takeCorrection()!.fields['_newTime'], '94.0');
  });

  testWidgets(
    'a segment at zero cannot consume recovery before video confirmation',
    (t) async {
      session = Session([content(position: 94), active]);
      monitor.start(const Settings(reload: true, delay: 1, sponsorBlock: true));
      await t.pump();
      segments.single.answer.complete([
        (start: 0.0, end: 9.0, category: SegmentCategory.sponsor),
      ]);
      now += const Duration(seconds: 1);
      await t.pump(now);
      expect(session.commands.single.action, Action.reload);
      session.events.add([
        end,
        VideoUpdate({
          'state': 1,
          'currentTime': 0,
          'duration': 120,
        }, identified: false),
      ]);
      await t.pump();
      expect(session.commands, hasLength(1));
      now += const Duration(seconds: 1);
      await t.pump(const Duration(seconds: 1));
      session.events.add([content(position: 1)]);
      await t.pump();
      expect(session.controls.single.action, Action.reload);
      now += const Duration(seconds: 1);
      session.events.add([content(position: 2)]);
      await t.pump(const Duration(seconds: 1));
      expect(session.commands.last.action, Action.correct);
      expect(session.commands.last.fields['_newTime'], '94.0');
      expect(monitor.state.seeks, 0);
      monitor.stop();
    },
  );
  test(
    'a lone reset timestamp just before the ad cannot trigger a reload at zero',
    () {
      player.apply([content(position: 94), content(position: 0), active]);
      now += const Duration(seconds: 2);
      expect(player.takeReload(1)!.fields['_currentTime'], '94');
    },
  );
  test('cancel recovery on new video, manual control, pause, changed length, expiry and legitimate seek', () {
    for (final item in [
      content(video: other, position: 0),
      content(position: 0, state: 2),
      content(position: 30),
      VideoUpdate({
        'videoId': id,
        'state': '1',
        'currentTime': 0,
        'duration': '240',
      }, identified: true),
      content(position: 0, live: true),
    ]) {
      player = Playback(() => now);
      reload();
      player.apply([item, content(position: 0), content(position: 1)]);
      expect(player.takeCorrection(), isNull);
    }
    player = Playback(() => now);
    reload();
    player.manualChange();
    player.apply([content(position: 0), content(position: 1)]);
    expect(player.takeCorrection(), isNull);
    reload();
    now += const Duration(seconds: 36);
    player.apply([content(position: 0), content(position: 1)]);
    expect(player.takeCorrection(), isNull);
  });

  test('Lounge title parsed for matching video only, preserved during ads, cleared on change', () {
    final fields = {
      'videoId': id,
      'currentTime': 35,
      'duration': 120,
      'state': '1',
    };
    for (final info in [
      {'title': 'Hello\nwereld'},
      {
        'videoData': {'videoId': id, 'title': 'Hello wereld'},
      },
      {
        'videoData': jsonEncode({'video_id': id, 'title': 'Hello wereld'}),
      },
    ]) {
      player = Playback(() => now);
      player.apply([
        VideoUpdate({...fields, ...info}, identified: true),
        active,
      ]);
      final media = player.status(12, null);
      expect(MediaStatus.from(media.toMap()).title, 'Hello wereld');
      player.apply([content(video: other)]);
      expect(player.title, isNull);
    }
    expect(
      VideoUpdate({
        ...fields,
        'videoData': {'videoId': other, 'title': 'Wrong'},
      }, identified: true).title,
      isNull,
    );
    expect(
      VideoUpdate({...fields, 'videoData': '{'}, identified: true).title,
      isNull,
    );
  });

  testWidgets(
    'ignore stale metadata on switch, embedded title overrides fallback and never reaches log',
    (t) async {
      session = Session([content()]);
      monitor.visible(true);
      monitor.start(const Settings());
      await t.pump();
      session.events.add([content(video: other)]);
      await t.pump();
      expect(titles.first.closed, isTrue);
      titles.first.answer.complete('Old');
      titles.last.answer.complete('New');
      await t.pump();
      expect(monitor.state.media?.title, 'New');
      session.events.add([
        VideoUpdate({
          'videoId': other,
          'title': 'Current',
          'state': 1,
          'currentTime': 12,
        }, identified: true),
      ]);
      await t.pump(const Duration(milliseconds: 400));
      expect(monitor.state.media?.title, 'Current');
      expect(monitor.state.log.join(), isNot(contains('Current')));
      monitor.stop();
    },
  );

  testWidgets(
    'autoplay appends one current recommendation with explicit empty queue',
    (t) async {
      final cursor = EventCursor();
      final events = cursor.accept(
        parseEvents(
          '[[1,["onHasPreviousNextChanged",{"hasNext":"false"}]],[2,["autoplayUpNext",{"videoId":"$other"}]]]',
        ),
      );
      session = Session([content(), ...events]);
      monitor.start(autoplay);
      await t.pump();
      expect(session.commands, isEmpty);
      now += const Duration(seconds: 2);
      await t.pump(now);
      expect(session.controls.single.body(3), {
        'count': '1',
        'ofs': '3',
        'req0__sc': 'addVideo',
        'req0_videoId': other,
      });
      expect(monitor.state.sent, 0);
      session.events.add(events);
      now += const Duration(seconds: 3);
      await t.pump(const Duration(seconds: 3));
      expect(session.controls, hasLength(1));
      monitor.stop();
    },
  );
  test('autoplay requires current playback and both signals and yields to existing queue', () {
    for (final events in <List<PlaybackUpdate>>[
      [content(), suggestion],
      [content(), empty],
      [
        content(),
        empty,
        suggestion,
        QueueUpdate.availability({'hasNext': 'true'}),
      ],
      [content(), empty, suggestion, const QueueUpdate(QueueEvent.modified)],
      [content(), empty, suggestion, content(video: other)],
      [content(), empty, suggestion, active],
      [content(state: 2), empty, suggestion],
      [content(live: true), empty, suggestion],
      [
        content(),
        empty,
        const QueueUpdate(QueueEvent.suggestion, suggestion: id),
      ],
      [
        content(),
        empty,
        const QueueUpdate(QueueEvent.suggestion, suggestion: 'wrong'),
      ],
      [
        content(),
        QueueUpdate.availability({'hasNext': null}),
        suggestion,
      ],
    ]) {
      player = Playback(() => now)..apply(events, autoplay: true);
      now += const Duration(seconds: 3);
      expect(player.takeAutoplay(), isNull);
    }
  });
  testWidgets(
    'turning off autoplay or enabling diagnosis cancels a pending add',
    (t) async {
      for (final settings in [
        const Settings(),
        autoplay.copyWith(diagnosis: true),
      ]) {
        session = Session([content(), empty, suggestion]);
        monitor.start(autoplay);
        await t.pump();
        monitor.configure(settings);
        now += const Duration(seconds: 3);
        await t.pump(const Duration(seconds: 3));
        monitor.configure(autoplay);
        await t.pump();
        expect(session.controls, isEmpty);
        monitor.stop();
      }
    },
  );
  testWidgets(
    'only SponsorBlock suppresses skip, reload, autoplay, media, volume and metadata but sends seek',
    (t) async {
      session = Session([content(), empty, suggestion, active]);
      monitor.visible(true);
      monitor.start(Settings.from(only.toMap()));
      await t.pump();
      now += const Duration(seconds: 2);
      await t.pump(now);
      expect(session.commands, isEmpty);
      session.events.add([yes]);
      await t.pump();
      expect(monitor.state.offer, isNull);
      session.events.add([end, content(), empty, suggestion]);
      await t.pump(const Duration(milliseconds: 400));
      for (final key in ['seek', 'volume', 'next', 'pause']) {
        expect(
          await monitor.media({
            'key': key,
            'value': .5,
            'revision': monitor.state.media?.revision,
          }),
          isFalse,
        );
      }
      expect(titles, isEmpty);
      segments.single.answer.complete([segment]);
      now += const Duration(seconds: 3);
      await t.pump(const Duration(seconds: 3));
      expect(
        session.commands.where((c) => c.action != Action.refresh).single.action,
        Action.seek,
      );
      expect(monitor.state.seeks, 1);
      monitor.stop();
    },
  );
  testWidgets('switching to SponsorBlock invalidates notification offer', (
    t,
  ) async {
    session = Session([content(), yes]);
    monitor.start(const Settings());
    await t.pump();
    final offer = monitor.state.offer!;
    monitor.configure(only);
    await monitor.skip(offer);
    expect(monitor.state.offer, isNull);
    expect(session.commands, isEmpty);
    monitor.stop();
  });

  testWidgets('leaving SponsorBlock only cannot revive a previous recovery', (
    t,
  ) async {
    const regular = Settings(reload: true, delay: 1);
    session = Session([content(position: 94), active]);
    monitor.start(regular);
    await t.pump();
    now += const Duration(seconds: 1);
    await t.pump(now);
    expect(session.commands.single.action, Action.reload);
    monitor.configure(only);
    monitor.configure(regular);
    session.events.add([end, content(position: 0), content(position: 1)]);
    await t.pump();
    // The isolated low reading requires a fresh status, never an old seek.
    expect(session.commands.map((command) => command.action), [
      Action.reload,
      Action.refresh,
    ]);
    now += const Duration(seconds: 2);
    await t.pump(const Duration(seconds: 2));
    session.events.add([content(position: 3)]);
    await t.pump();
    expect(session.controls.single.action, Action.reload);
    monitor.stop();
  });

  test('an echo of the old position must not consume the one correction', () {
    reload();
    player.apply([content(position: 94)]);
    expect(player.takeCorrection(), isNull);
    now += const Duration(seconds: 1);
    player.apply([content(position: 0)]);
    expect(player.takeCorrection(), isNull);
    now += const Duration(seconds: 1);
    player.apply([content(position: 1)]);
    expect(player.takeCorrection(), isNull);
    now += const Duration(seconds: 1);
    player.apply([content(position: 2)]);
    expect(player.takeCorrection()!.fields['_newTime'], '94.0');
  });
  test(
    'pair adjacent nowPlaying identity and position but reject stale identity',
    () {
      for (final seconds in [1, 5]) {
        player = Playback(() => now);
        reload();
        player.apply([
          VideoUpdate({'videoId': id, 'state': 3}, identified: true),
        ]);
        now += Duration(seconds: seconds);
        player.apply([
          VideoUpdate({
            'state': 1,
            'currentTime': 1,
            'duration': 120,
          }, identified: false),
        ]);
        expect(player.takeCorrection(), isNull);
        now += const Duration(seconds: 1);
        player.apply([
          VideoUpdate({
            'state': 1,
            'currentTime': 2,
            'duration': 120,
          }, identified: false),
        ]);
        expect(
          player.takeCorrection()?.action,
          seconds == 1 ? Action.correct : null,
        );
      }
    },
  );
  test('a change of list invalidates pending autoplay', () {
    player.apply([
      content(),
      empty,
      suggestion,
      VideoUpdate({
        'videoId': id,
        'listId': 'PL_new',
        'state': 1,
        'currentTime': 35,
        'duration': 120,
      }, identified: true),
    ], autoplay: true);
    now += const Duration(seconds: 3);
    expect(player.takeAutoplay(), isNull);
  });
}
