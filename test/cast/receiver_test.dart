import 'dart:async';
import 'dart:typed_data';

import 'package:castskip/cast/codec.dart';
import 'package:castskip/cast/receiver.dart';
import 'package:castskip/monitor/model.dart';
import 'package:flutter_test/flutter_test.dart';

class Wire implements CastWire {
  final inbox = StreamController<CastMessage>();
  final sent = <CastMessage>[];
  @override
  Future<Stream<CastMessage>> open(String ip) async => inbox.stream;
  @override
  void send(CastMessage message) => sent.add(message);
  @override
  void close() => inbox.close();

  void status([String? transport, Map? volume]) {
    inbox.add(
      CastMessage('receiver-0', '*', receiverNs, {
        'type': 'RECEIVER_STATUS',
        'status': {
          'volume': ?volume,
          'applications': [
            {'appId': 'OTHER', 'displayName': 'YouTube'},
            if (transport != null)
              {
                'appId': '233637DE',
                'transportId': transport,
                'sessionId': 'session',
                'namespaces': [
                  {'name': mdxNs},
                ],
              },
          ],
        },
      }),
    );
  }
}

void main() {
  test('framing handles arbitrary fragmentation, concatenation and long UTF-8 payloads', () async {
    final encoded = CastMessage('a', 'b', 'c', {'title': 'é' * 180}).encode();
    expect(ByteData.sublistView(encoded).getUint32(0), encoded.length - 4);
    expect(encoded.sublist(4, 17), [
      8,
      0,
      18,
      1,
      97,
      26,
      1,
      98,
      34,
      1,
      99,
      40,
      0,
    ]);
    final frames = await CastMessage.frames(
      Stream.fromIterable([
        for (final b in encoded) Uint8List.fromList([b]),
        Uint8List.fromList([...encoded, ...encoded]),
      ]),
    ).toList();
    expect(frames.length, 3);
    expect(frames.last.payload['title'], 'é' * 180);
  });
  test('reject oversized or incomplete Cast envelopes', () async {
    for (final raw in [
      [1, 0, 0, 1],
      [0, 0, 0, 0],
      [0, 0, 0, 8, 2],
      [0, 0, 0, 2, 18, 22],
    ]) {
      await expectLater(
        CastMessage.frames(Stream.value(Uint8List.fromList(raw))).toList(),
        throwsFormatException,
      );
    }
  });
  testWidgets(
    'wait for actual status, connect MDX to active transport, pong and detect change',
    (t) async {
      final wire = Wire();
      final receiver = Receiver(wire: wire);
      final phases = <Phase>[];
      final screens = <String>[];
      final volumes = <CastVolume?>[];
      final watching = receiver.watch(
        '10.0.0.2',
        phases.add,
        screens.add,
        onVolume: volumes.add,
      );
      await t.pump();
      expect(wire.sent.map((m) => m.payload['type']), [
        'CONNECT',
        'GET_STATUS',
      ]);
      wire.status();
      await t.pump();
      expect(phases, [Phase.waiting]);
      wire.status('active');
      await t.pump();
      expect(wire.sent.last.destination, 'active');
      expect(wire.sent.last.namespace, mdxNs);
      expect(wire.sent.map((m) => m.payload['type']), [
        'CONNECT',
        'GET_STATUS',
        'CONNECT',
        'getMdxSessionStatus',
      ]);
      for (final source in ['old', 'active']) {
        wire.inbox.add(
          CastMessage(source, receiver.sender, mdxNs, {
            'type': 'mdxSessionStatus',
            'data': {'screenId': source},
          }),
        );
      }
      wire.inbox.add(
        const CastMessage('receiver-0', '*', heartbeatNs, {'type': 'PING'}),
      );
      await t.pump();
      expect(wire.sent.last.payload['type'], 'PONG');
      expect(screens, ['active']);
      expect(receiver.setVolume(level: .2), isFalse);
      wire.status('active', {
        'level': .6,
        'muted': false,
        'controlType': 'attenuation',
      });
      await t.pump();
      expect(volumes.single, (level: .6, muted: false));
      expect(receiver.setVolume(level: double.nan), isFalse);
      expect(receiver.setVolume(level: .3), isTrue);
      expect(wire.sent.last.destination, 'receiver-0');
      expect(wire.sent.last.namespace, receiverNs);
      expect(wire.sent.last.payload['type'], 'SET_VOLUME');
      expect(wire.sent.last.payload['volume'], {'level': .3});
      expect(receiver.setVolume(muted: true), isTrue);
      expect(wire.sent.last.payload['volume'], {'muted': true});
      wire.status('active', {
        'level': 1,
        'muted': false,
        'controlType': 'fixed',
      });
      await t.pump();
      expect(receiver.setVolume(level: .4), isFalse);
      final changed = expectLater(watching, throwsA(isA<SessionChanged>()));
      wire.status('replacement');
      await t.pump();
      await changed;
      receiver.close();
    },
  );
  testWidgets(
    'valid status survives missing pong and a late MDX check without rebinding',
    (t) async {
      final wire = Wire();
      final receiver = Receiver(wire: wire);
      final screens = <String>[];
      final watch = receiver.watch('10.0.0.2', (_) {}, screens.add);
      await t.pump();
      void mdx() => wire.inbox.add(
        const CastMessage('active', '*', mdxNs, {
          'type': 'mdxSessionStatus',
          'data': {'screenId': 'same'},
        }),
      );
      wire.status('active');
      mdx();
      await t.pump();
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(seconds: 8));
        wire.status('active');
        await t.pump();
      }
      await t.pump(const Duration(seconds: 2));
      expect(
        wire.sent.where((m) => m.payload['type'] == 'getMdxSessionStatus'),
        hasLength(3),
      );
      mdx();
      await t.pump();
      await t.pump(const Duration(seconds: 6));
      wire.status('active');
      await t.pump();
      expect(screens, ['same']);
      receiver.close();
      await watch;
    },
  );

  testWidgets(
    'an established receiver can miss one status but must eventually answer',
    (t) async {
      final wire = Wire();
      final receiver = Receiver(wire: wire);
      final done = expectLater(
        receiver.watch('10.0.0.2', (_) {}, (_) {}),
        throwsA(
          isA<TimeoutException>().having(
            (e) => e.message,
            'stage',
            'GET_STATUS',
          ),
        ),
      );
      await t.pump();
      wire.status();
      await t.pump();
      for (var i = 0; i < 3; i++) {
        await t.pump(const Duration(seconds: 8));
        wire.inbox.add(
          const CastMessage('receiver-0', '*', heartbeatNs, {'type': 'PONG'}),
        );
        await t.pump();
      }
      expect(
        wire.sent.where((m) => m.payload['type'] == 'GET_STATUS'),
        hasLength(3),
      );
      await t.pump(const Duration(seconds: 4));
      await done;
      receiver.close();
    },
  );

  testWidgets('silent Cast times out and releases timers', (t) async {
    final receiver = Receiver(wire: Wire());
    final done = expectLater(
      receiver.watch('10.0.0.2', (_) {}, (_) {}),
      throwsA(isA<TimeoutException>()),
    );
    await t.pump();
    await t.pump(const Duration(seconds: 11));
    await done;
    receiver.close();
  });
}
