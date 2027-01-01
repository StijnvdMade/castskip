import 'package:castskip/lounge/client.dart';
import 'package:castskip/lounge/command.dart';
import 'package:castskip/lounge/events.dart';
import 'package:castskip/monitor/monitor.dart';
import 'package:castskip/monitor/playback.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lounge/lounge_test.dart' show FakeHttp;
import 'monitor_test.dart' show CastStub;
import 'playback_test.dart'
    show Session, active, content, end, id, other, standard;

void main() {
  var now = Duration.zero;
  late Playback player;

  setUp(() {
    now = Duration.zero;
    player = Playback(() => now);
  });

  LoungeCommand? afterDelay() {
    now += const Duration(seconds: 1);
    return player.takeReload(1);
  }

  test('the offset-based setPlaylist form sends elapsed content time even after a refresh', () async {
    final http = FakeHttp();
    http.responses.addAll([
      'ok',
      '[[2,["nowPlaying",{"videoId":"$id","state":"1","currentTime":"82.5","duration":"120","listId":"PL_x","index":"4"}]]]',
      '[[3,["onStateChange",{"state":"3","currentTime":"0"}]],[4,["adPlaying",{"contentVideoId":"$id","currentTime":"0"}]]]',
      'ok',
    ]);
    final lounge = Lounge('client', transport: http);
    await lounge.bind('screen');
    await lounge.send(const LoungeCommand.refresh());
    player.apply(await lounge.poll());
    now += const Duration(seconds: 4);
    player.apply(await lounge.poll());
    await lounge.send(afterDelay()!);
    expect(Uri.splitQueryString(http.calls.last.body), {
      'count': '1',
      'ofs': '1',
      'req0__sc': 'setPlaylist',
      'req0_currentTime': '86',
      'req0_videoId': id,
      'req0_listId': 'PL_x',
      'req0_currentIndex': '4',
      'req0_audioOnly': 'false',
    });
    lounge.close();
  });

  test(
    'a second reset sample cannot turn an unsafe zero into a valid target',
    () {
      player.apply([
        content(position: 94),
        content(position: 0),
        content(position: 0),
        active,
      ]);
      expect(afterDelay()!.fields['_currentTime'], '94');
    },
  );

  test('buffering, a reset or pause and an ad cannot rewind the video', () {
    for (final state in [1, 2]) {
      player = Playback(() => now);
      player.apply([
        content(position: 94),
        content(position: 0, state: 3),
        content(position: 0, state: state),
        active,
      ]);
      expect(
        afterDelay()!.fields['_currentTime'],
        '94',
        reason: 'state $state',
      );
    }
  });

  test('a clock projected from a reset is not proof of content progress', () {
    player.apply([
      content(position: 65),
      content(position: 0),
      content(position: 1),
    ]);
    now += const Duration(seconds: 6);
    player.apply([active]);
    expect(afterDelay()!.fields['_currentTime'], '71');
  });

  test('an actual new video can still start with an identified pre-roll', () {
    player.apply([
      content(position: 94),
      content(video: other, position: 0, state: 5),
      active,
    ]);
    final command = afterDelay()!;
    expect(command.fields['_currentTime'], '0');
    expect(command.fields['_videoId'], other);
  });

  test(
    'an initial playing, paused or buffering zero is not a cued pre-roll',
    () {
      for (final state in [1, 2, 3]) {
        player = Playback(() => now);
        player.apply([content(state: state, position: 0), active]);
        expect(afterDelay(), isNull, reason: 'state $state');
      }
    },
  );

  testWidgets(
    'one message explains a refused reset without logging identifiers',
    (t) async {
      final session = Session([content(position: 0), active]);
      final monitor = Monitor(
        (_) {},
        now: () => now,
        castFactory: CastStub.new,
        loungeFactory: (_) => session,
      );
      monitor.start(standard);
      await t.pump();
      session.events.add([active]);
      now += const Duration(seconds: 2);
      await t.pump(now);
      expect(session.controls, isEmpty);
      expect(
        monitor.state.log.where((s) => s.contains('Geen herlading')),
        hasLength(1),
      );
      expect(monitor.state.log.join(), isNot(contains(id)));
      monitor.stop();
    },
  );

  test(
    'a stale ad status after reload cannot prevent checking the position',
    () {
      player.apply([content(position: 94), active]);
      expect(afterDelay()!.action, Action.reload);
      now += const Duration(seconds: 1);
      player.apply([active]);
      now += const Duration(seconds: 3);
      expect(player.takeCorrection(), isNull);
      now += const Duration(seconds: 3);
      expect(player.recovering, isTrue);
      player.apply([content(position: 3)]);
      expect(player.takeCorrection(), isNull);
      now += const Duration(seconds: 2);
      player.apply([content(position: 5)]);
      expect(player.takeCorrection()?.fields['_newTime'], '94.0');
    },
  );

  test('a zero and another ad cannot cause a second automatic attempt', () {
    player.apply([content(position: 94), active]);
    expect(afterDelay()!.fields['_currentTime'], '94');
    now += const Duration(milliseconds: 100);
    player.apply([end, content(position: 0), active]);
    expect(afterDelay(), isNull);
    now += const Duration(seconds: 2);
    expect(player.takeReload(1), isNull);
  });

  test(
    'an identified zero cannot trigger a seek based on elapsed time alone',
    () {
      player.apply([content(position: 94), active]);
      expect(afterDelay()!.action, Action.reload);
      player.apply([end, content(position: 0)]);
      now += const Duration(seconds: 4);
      expect(player.takeCorrection(), isNull);
      expect(player.recovering, isTrue);
      player.apply([content(position: 95)]);
      expect(player.takeCorrection(), isNull);
      expect(player.recovering, isFalse);
    },
  );

  test('a skip offer supersedes retries without losing the position of a sent reload', () {
    player.apply([content(position: 94), active]);
    expect(afterDelay()!.action, Action.reload);
    player.apply([
      AdUpdate.read({'adState': 1, 'isSkipEnabled': true}),
    ]);
    now += const Duration(seconds: 4);
    expect(afterDelay(), isNull);
    player.apply([end, content(position: 2)]);
    expect(player.takeCorrection(), isNull);
    now += const Duration(seconds: 1);
    player.apply([content(position: 3)]);
    expect(player.takeCorrection()?.fields['_newTime'], '94.0');
  });

  testWidgets(
    'a zero during reload must not consume the only correction before playback',
    (t) async {
      final session = Session([content(position: 94), active]);
      final monitor = Monitor(
        (_) {},
        now: () => now,
        castFactory: CastStub.new,
        loungeFactory: (_) => session,
      );
      monitor.start(standard);
      await t.pump();
      Future<void> advance() async {
        now += const Duration(seconds: 1);
        await t.pump(const Duration(seconds: 1));
      }

      await advance();
      expect(session.commands.single.action, Action.reload);
      session.events.add([end, content(position: 0)]);
      await t.pump();
      expect(session.commands, hasLength(1));
      await advance();
      session.events.add([content(state: 3, position: 0)]);
      await t.pump();
      await advance();
      session.events.add([content(position: 1)]);
      await t.pump();
      expect(session.controls, hasLength(1));
      await advance();
      session.events.add([content(position: 2)]);
      await t.pump();
      final corrections = session.commands.where(
        (c) => c.action == Action.correct,
      );
      expect(corrections.single.fields['_newTime'], '94.0');
      expect(monitor.state.sent, 1);
      expect(monitor.state.log.join(), contains('doel 94 s'));
      expect(monitor.state.log.join(), contains('Hervatcorrectie · van 2 s'));
      expect(monitor.state.log.join(), isNot(contains(id)));
      monitor.stop();
    },
  );
}
