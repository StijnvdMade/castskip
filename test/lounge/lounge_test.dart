import 'package:castskip/lounge/command.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:castskip/lounge/client.dart';
import 'package:castskip/lounge/events.dart';
import 'package:castskip/monitor/failure.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeHttp implements Transport {
  final calls =
      <
        ({Uri uri, Map<String, String> headers, String body, Duration timeout})
      >[];
  final responses = <Object>[
    '{"screens":[{"loungeToken":"test/+&"}]}',
    '[[0,["c","sid",null,8]],[1,["S","gs"]]]',
  ];
  bool closed = false;
  @override
  Future<String> post(
    Uri uri,
    Map<String, String> headers,
    String body,
    Duration timeout,
  ) async {
    calls.add((uri: uri, headers: headers, body: body, timeout: timeout));
    final result = responses.removeAt(0);
    if (result is String) return result;
    if (result is Future<String>) return result;
    throw result;
  }

  @override
  void close() => closed = true;
}

void main() {
  test(
    'plain, prefixed UTF-8/UTF-16 frames, whitespace, escapes and nesting',
    () {
      final first = jsonEncode([
        [
          0,
          [
            'noop',
            {'x': '"]\\[é'},
          ],
        ],
      ]);
      const second = '[[1,["onAdStateChange",{"isSkipEnabled":true}]]]';
      for (final n in [utf8.encode(first).length, first.length]) {
        final result = parseEvents(
          ' \n$n\r\n$first\n${second.length + 1}\n$second\n[[2,["noop"]]]',
        );
        expect(result.map((e) => e.name), ['noop', 'onAdStateChange', 'noop']);
      }
      expect(parseEvents(' '), isEmpty);
    },
  );
  test('malformed batches fail atomically', () {
    for (final input in [
      '[][][',
      '1\n[]',
      'x\n[]',
      '2',
      '[[1.5,["x"]]]',
      '[[-1,[]]]',
      '[[1,null]]',
      '[[1,["noop"]],[2]]',
      '[[0,["x"]]]oops',
    ]) {
      expect(() => parseEvents(input), throwsFormatException, reason: input);
    }
  });
  test('only explicit booleans and true strings enable a skip', () {
    for (final v in [
      true,
      'TRUE',
      'tRue',
      false,
      1,
      '1',
      ' true ',
      null,
      {},
      'false',
    ]) {
      expect(
        AdUpdate.read({'isSkipEnabled': v, 'isSkippable': true}).enabled,
        [true, 'TRUE', 'tRue'].contains(v),
      );
    }
    expect(AdUpdate.read({'isSkippable': true}).enabled, isFalse);
    expect(
      AdUpdate.read({'adState': 'ended', 'isSkipEnabled': true}).enabled,
      isFalse,
    );
    expect(
      AdUpdate.read({'adState': 'secret', 'videoId': 'secret'}).description,
      isNot(contains('secret')),
    );
  });
  test(
    'ACK increases only once, last relevant update wins, ad end revokes',
    () {
      final cursor = EventCursor();
      expect(cursor.ack, -1);
      const yes = '["onAdStateChange",{"isSkipEnabled":"true"}]';
      final batch = parseEvents(
        '[[2,$yes],[2,$yes],[1,$yes],[4,["onAdStateChange",{}]],[5,["noop"]]]',
      );
      final updates = cursor.accept(batch);
      expect(updates.whereType<AdUpdate>().map((u) => u.enabled), [
        true,
        false,
      ]);
      expect(cursor.ack, 5);
      expect(cursor.accept(batch), isEmpty);
      expect(
        cursor
            .accept(parseEvents('[[6,$yes],[7,["onAdEnded"]]]'))
            .whereType<AdUpdate>()
            .last
            .enabled,
        isFalse,
      );
    },
  );
  test('pair, bind, poll and command forms, independent counters reset on new bind', () async {
    for (var attempt = 0; attempt < 2; attempt++) {
      final http = FakeHttp();
      http.responses.addAll(['[[6,["noop"]]]', 'ok', '[]', 'ok']);
      final session = Lounge('client', transport: http);
      await session.bind('A+B &');
      await session.poll();
      await session.send(const LoungeCommand.skip());
      await session.poll();
      await session.send(const LoungeCommand.skip());
      final calls = http.calls;
      expect(calls.first.uri.scheme, 'https');
      expect(calls.first.uri.host, 'www.youtube.com');
      expect(calls.first.body, 'screen_ids=A%2BB+%26');
      expect(calls[1].uri.queryParameters, {
        'VER': '8',
        'CVER': '1',
        'RID': '0',
      });
      expect(Uri.splitQueryString(calls[1].body)['id'], 'client');
      expect(calls[2].timeout.inSeconds, 45);
      expect(calls[2].uri.queryParameters['AID'], '1');
      expect(calls[2].uri.queryParameters['loungeIdToken'], 'test/+&');
      expect(calls[3].uri.queryParameters, {
        'SID': 'sid',
        'gsessionid': 'gs',
        'RID': '1',
        'VER': '8',
        'CVER': '1',
      });
      expect(calls[3].headers['X-YouTube-LoungeId-Token'], 'test/+&');
      expect(calls[3].body, 'count=1&ofs=0&req0__sc=skipAd');
      expect(calls[4].uri.queryParameters['AID'], '6');
      expect(calls[4].uri.queryParameters['RID'], 'rpc');
      expect(calls[5].uri.queryParameters['RID'], '2');
      expect(calls[5].body, 'count=1&ofs=1&req0__sc=skipAd');
      session.close();
      expect(http.closed, isTrue);
      await expectLater(
        session.send(const LoungeCommand.skip()),
        throwsA(isA<LoungeEnded>()),
      );
    }
  });
  test(
    'timeout consumes RID and ofs while the next form still starts with req0',
    () async {
      final http = FakeHttp();
      final pending = Completer<String>();
      http.responses.addAll([pending.future, 'ok']);
      final lounge = Lounge('client', transport: http);
      await lounge.bind('screen');
      final first = lounge.send(const LoungeCommand.refresh());
      pending.completeError(TimeoutException('test transport'));
      await expectLater(first, throwsA(isA<TimeoutException>()));
      await lounge.send(LoungeCommand.seek(106));
      expect(http.calls[2].uri.queryParameters['RID'], '1');
      expect(http.calls[2].body, 'count=1&ofs=0&req0__sc=getNowPlaying');
      expect(http.calls[3].uri.queryParameters['RID'], '2');
      expect(
        http.calls[3].body,
        'count=1&ofs=1&req0__sc=seekTo&req0_newTime=106.0',
      );
      lounge.close();
    },
  );
  test('reject incomplete bind and changed session in poll', () async {
    final http = FakeHttp()..responses.removeLast();
    http.responses.add('[[0,["c","only"]]]');
    await expectLater(
      Lounge('x', transport: http).bind('screen'),
      throwsFormatException,
    );
    final next = FakeHttp();
    next.responses.add('[[2,["S","another"]]]');
    final session = Lounge('x', transport: next);
    await session.bind('screen');
    await expectLater(session.poll(), throwsA(isA<LoungeEnded>()));
  });
  test('poll may overlap one command, never two commands', () async {
    final http = FakeHttp();
    final pending = Completer<String>();
    http.responses.addAll([pending.future, 'ok']);
    final session = Lounge('x', transport: http);
    await session.bind('screen');
    final poll = session.poll();
    await expectLater(session.poll(), throwsStateError);
    final skip = session.send(const LoungeCommand.skip());
    await expectLater(
      session.send(const LoungeCommand.skip()),
      throwsStateError,
    );
    await skip;
    session.close();
    pending.complete('[]');
    await expectLater(poll, throwsA(isA<LoungeEnded>()));
  });
  test('timeout, server and session errors retry, TLS fails closed, no secret leakage', () {
    for (final e in [
      for (final code in [400, 404, 408, 429, 500, 503]) LoungeHttp(code),
      TimeoutException('secret'),
      const SocketException('secret'),
    ]) {
      expect(recoverable(e), isTrue);
      expect(safeReason(e), isNot(contains('secret')));
    }
    for (final e in [
      HandshakeException('secret'),
      LoungeHttp(403),
      FormatException('secret'),
      StateError('secret'),
    ]) {
      expect(recoverable(e), isFalse);
      expect(safeReason(e), isNot(contains('secret')));
    }
    for (var i = 1; i <= 8; i++) {
      final delay = backoff(i, Random(9)).inMilliseconds;
      expect(
        delay,
        inInclusiveRange(min(30000, 1000 << i), min(30000, (1000 << i) + 750)),
      );
    }
  });
}
