import 'dart:async';
import 'dart:convert';

import 'package:castskip/lounge/command.dart';
import 'package:castskip/lounge/events.dart';
import 'package:castskip/lounge/recommendation.dart';
import 'package:castskip/monitor/model.dart';
import 'package:castskip/monitor/monitor.dart';
import 'package:castskip/monitor/playback.dart';
import 'package:flutter_test/flutter_test.dart';

import 'monitor_test.dart' show CastStub;
import 'playback_test.dart'
    show content, id, other, active, end, Session, segment;

class Recommendations implements RecommendationSource {
  final answer = Completer<String?>();
  bool closed = false;
  String? requested;
  @override
  Future<String?> fetch(String video) {
    requested = video;
    return answer.future;
  }

  @override
  void close() => closed = true;
}

const empty = QueueUpdate(QueueEvent.availability, hasNext: false);
const next = QueueUpdate(QueueEvent.availability, hasNext: true);
const suggestion = QueueUpdate(QueueEvent.suggestion, suggestion: other);

void main() {
  var now = Duration.zero;
  late Playback player;

  void advance(int seconds) => now += Duration(seconds: seconds);
  void apply(List<PlaybackUpdate> batch) => player.apply(batch, autoplay: true);

  setUp(() {
    now = Duration.zero;
    player = Playback(() => now);
  });

  test(
    'identical status in every poll cannot indefinitely postpone addVideo',
    () {
      apply([content(), empty, suggestion]);
      for (var i = 1; i <= 2; i++) {
        advance(1);
        apply([content(position: 12.0 + i), empty, suggestion]);
        if (i == 1) expect(player.takeAutoplay(), isNull);
      }
      expect(player.takeAutoplay()?.action, Action.append);
      advance(3);
      apply([empty, suggestion]);
      expect(player.takeAutoplay(), isNull);
    },
  );

  test('bind can report queue and recommendation before the first nowPlaying', () {
    final cursor = EventCursor();
    apply(
      cursor.accept(
        parseEvents(
          '[[1,["onHasPreviousNextChanged",{"hasNext":"false"}]],'
          '[2,["autoplayUpNext",{"videoId":"$other"}]],'
          '[3,["nowPlaying",{"videoId":"$id","state":1,"duration":120,"currentTime":30,"listId":"PL_x"}]]]',
        ),
      ),
    );
    advance(2);
    expect(player.takeAutoplay()?.fields['_videoId'], other);
  });

  test(
    'a queue update arriving during a pre-roll still requires playing content',
    () {
      apply([content(), active, empty, suggestion]);
      advance(3);
      expect(player.takeAutoplay(), isNull);
      apply([end, content(position: 14)]);
      expect(player.takeAutoplay()?.action, Action.append);
    },
  );

  test('SponsorBlock cannot jump to the end or the final three seconds', () {
    for (final end in [117.0, 119.9, 120.0]) {
      player = Playback(() => now)..apply([content(position: 98)]);
      expect(
        player.takeSegment([
          (start: 96.0, end: end, category: SegmentCategory.outro),
        ]),
        isNull,
      );
    }
    expect(
      player.takeSegment([
        (start: 96.0, end: 109.0, category: SegmentCategory.sponsor),
      ])?.end,
      109,
    );
  });

  test('a different recommendation needs its own settling period', () {
    apply([content(), empty, suggestion]);
    advance(2);
    apply([
      const QueueUpdate(QueueEvent.suggestion, suggestion: '123456789ab'),
    ]);
    expect(player.takeAutoplay(), isNull);
    advance(2);
    expect(player.takeAutoplay()?.fields['_videoId'], '123456789ab');
  });

  test('old signals must be renewed and settle again', () {
    apply([content(), empty, suggestion]);
    advance(32);
    apply([content(position: 44), empty]);
    expect(player.takeAutoplay(), isNull);
    advance(3);
    apply([suggestion]);
    expect(player.takeAutoplay(), isNull);
    advance(2);
    expect(player.takeAutoplay()?.action, Action.append);
  });

  test('late initial evidence and mismatched owners are not trusted', () {
    apply([empty, suggestion]);
    advance(4);
    apply([content()]);
    advance(2);
    expect(player.takeAutoplay(), isNull);
    apply([
      const QueueUpdate(QueueEvent.availability, hasNext: false, owner: other),
      suggestion,
    ]);
    advance(2);
    expect(player.takeAutoplay(), isNull);
  });

  test(
    'a segment jump needs another sample but preserves the recommendation',
    () {
      apply([content(), empty, suggestion]);
      expect(player.takeSegment([segment]), segment);
      advance(2);
      expect(player.takeAutoplay(), isNull);
      apply([content(position: 23)]);
      expect(player.takeAutoplay()?.action, Action.append);
    },
  );

  test(
    'only explicit autoplay destinations for the requested video qualify',
    () {
      String page(String owner, String candidate, {bool overlay = false}) {
        final data = {
          'currentVideoEndpoint': {
            'watchEndpoint': {'videoId': owner},
          },
          'unrelatedVideoRenderer': {'videoId': '123456789ab'},
          if (overlay)
            'playerOverlays': {
              'playerOverlayRenderer': {
                'autoplay': {
                  'playerOverlayAutoplayRenderer': {'videoId': candidate},
                },
              },
            }
          else
            'contents': {
              'twoColumnWatchNextResults': {
                'autoplay': {
                  'autoplay': {
                    'sets': [
                      {
                        'autoplayVideo': {
                          'watchEndpoint': {'videoId': candidate},
                        },
                      },
                    ],
                  },
                },
              },
            },
        };
        return '<script>var ytInitialData = ${jsonEncode(data)};</script>';
      }

      for (final overlay in [true, false]) {
        final valid = page(id, other, overlay: overlay);
        expect(YouTubeRecommendation.parse(valid, id), other);
        expect(
          YouTubeRecommendation.parse(
            valid.replaceFirst('var ytInitialData', 'window["ytInitialData"]'),
            id,
          ),
          other,
        );
        for (final invalid in [
          page(other, other, overlay: overlay),
          page(id, id, overlay: overlay),
          page(id, 'not-valid', overlay: overlay),
          valid.replaceAll('autoplay', 'irrelevant'),
          valid.replaceFirst('</script>', ''),
          '<script>var ytInitialData = {invalid};</script>',
          '<html>Consent required</html>',
        ]) {
          expect(YouTubeRecommendation.parse(invalid, id), isNull);
        }
      }
    },
  );

  const enabled = Settings(autoplay: true);
  late Monitor monitor;
  late Session session;
  late List<Recommendations> calls;

  setUp(() {
    calls = [];
    monitor = Monitor(
      (_) {},
      now: () => now,
      castFactory: CastStub.new,
      loungeFactory: (_) => session,
      recommendationFactory: () {
        final source = Recommendations();
        calls.add(source);
        return source;
      },
    );
  });

  Future<void> start(
    WidgetTester t,
    List<PlaybackUpdate> batch, [
    Settings settings = enabled,
  ]) async {
    session = Session(batch);
    monitor.start(settings);
    await t.pump();
    advance(2);
    await t.pump(const Duration(seconds: 2));
  }

  testWidgets(
    'empty autoplayUpNext falls back once, only appending a different video',
    (t) async {
      await start(t, [
        content(),
        empty,
        const QueueUpdate(QueueEvent.suggestion),
      ]);
      expect(calls.single.requested, id);
      calls.single.answer.complete(other);
      await t.pump();
      advance(3);
      session.events.add([content(position: 17), empty]);
      await t.pump(const Duration(seconds: 3));
      expect(session.controls.single.fields, {
        '__sc': 'addVideo',
        '_videoId': other,
      });
      expect(monitor.state.sent, 0);
      expect(calls, hasLength(1));
      session.events.add([next]);
      await t.pump();
      expect(monitor.state.log.join(), contains('volgende video klaar'));
      expect(monitor.state.log.join(), isNot(contains(id)));
      expect(monitor.state.log.join(), isNot(contains(other)));
      monitor.stop();
    },
  );

  testWidgets(
    'an initial opt-in uses fresh passive signals without earlier requests',
    (t) async {
      await start(t, [content(), empty, suggestion], const Settings());
      expect(calls, isEmpty);
      expect(session.controls, isEmpty);
      monitor.configure(enabled);
      await t.pump();
      expect(session.controls.single.action, Action.append);
      monitor.stop();
    },
  );

  testWidgets(
    'never consult public page without opt-in, empty queue or safe playback',
    (t) async {
      for (final (settings, batch) in [
        (const Settings(), [content(), empty]),
        (enabled.copyWith(diagnosis: true), [content(), empty]),
        (
          enabled.copyWith(sponsorOnly: true, categories: const {}),
          [content(), empty],
        ),
        (enabled, [content()]),
        (enabled, [content(), empty, next]),
        (enabled, [content(live: true), empty]),
        (enabled, [content(), active, empty]),
        (enabled, [content(state: 2), empty]),
        (enabled, [content(), empty, content(state: 0)]),
      ]) {
        await start(t, batch.cast<PlaybackUpdate>(), settings);
        expect(calls, isEmpty);
        expect(session.controls, isEmpty);
        monitor.stop();
      }
    },
  );

  testWidgets(
    'queue, video, ad, pause, Stop or mode change cancels a late result',
    (t) async {
      for (final change in <Object>[
        next,
        const QueueUpdate(QueueEvent.modified),
        content(video: '123456789ab'),
        active,
        content(state: 2),
        content(state: 0),
        const Settings(),
        enabled.copyWith(sponsorOnly: true, categories: const {}),
        enabled.copyWith(diagnosis: true),
        'stop',
      ]) {
        await start(t, [content(), empty]);
        final request = calls.last;
        if (change is PlaybackUpdate) {
          session.events.add([change]);
        } else if (change is Settings) {
          monitor.configure(change);
        } else {
          monitor.stop();
        }
        await t.pump();
        expect(request.closed, isTrue);
        request.answer.complete(other);
        await t.pump();
        expect(session.controls, isEmpty);
        monitor.stop();
      }
    },
  );

  testWidgets('new Lounge recommendation wins while public lookup is pending', (
    t,
  ) async {
    await start(t, [content(), empty]);
    session.events.add([suggestion]);
    await t.pump();
    expect(calls.single.closed, isTrue);
    calls.single.answer.complete('123456789ab');
    advance(2);
    await t.pump(const Duration(seconds: 2));
    expect(session.controls.single.fields['_videoId'], other);
    monitor.stop();
  });

  testWidgets(
    'unavailable recommendation never restarts the session or retries in a loop',
    (t) async {
      await start(t, [content(), empty]);
      calls.single.answer.completeError(TimeoutException('sensitive'));
      await t.pump();
      advance(7);
      session.events.add([content(position: 21), empty]);
      await t.pump(const Duration(seconds: 7));
      expect(session.controls, isEmpty);
      expect(calls, hasLength(1));
      expect(monitor.state.log.join(), isNot(contains('sensitive')));
      expect(monitor.state.log.join(), contains('niet bereikbaar'));
      expect(monitor.state.phase, Phase.monitoring);
      monitor.stop();
    },
  );

  testWidgets(
    'an ended event logs the last report and sends no transport commands',
    (t) async {
      await start(t, [content(position: 113)]);
      session.events.add([content(state: 0, position: 0), content(state: 0)]);
      await t.pump();
      expect(session.controls, isEmpty);
      expect(
        monitor.state.log.where((s) => s.contains('113 van 120 s')),
        hasLength(1),
      );
      expect(monitor.state.log.join(), isNot(contains(id)));
      monitor.stop();
    },
  );
}
