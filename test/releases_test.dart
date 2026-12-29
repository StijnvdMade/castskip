import 'dart:convert';

import 'package:castskip/platform/control.dart';
import 'package:castskip/platform/releases.dart';
import 'package:castskip/ui/home.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object> release(
  int build, {
  bool draft = false,
  String variant = 'test',
  String state = 'uploaded',
}) => {
  'draft': draft,
  'prerelease': true,
  'tag_name': 'v0.4.0-build.$build',
  'assets': [
    {
      'state': state,
      'name': 'CastSkip-0.4.0-$build-$variant-arm64-0abb1234.apk',
    },
  ],
};

void main() {
  test('only uploaded app builds with a matching tag count, including pre-releases', () {
    final best = Releases.parse(
      jsonEncode([
        release(1006, draft: true),
        release(1005, state: 'pending'),
        release(1004, variant: 'x86'),
        {...release(1007), 'tag_name': 'v9.0.0'},
        release(1003, variant: 'release'),
        release(1001),
      ]),
    )!;
    expect(best.build, 1003);
    expect(Releases.newer(best, '0.5.0', 5), isFalse);
    expect(Releases.newer(best, '0.4.0', 1002), isTrue);
    expect(Releases.newer(best, '0.4.0', 1003), isFalse);
    expect(best.test, isFalse);
    expect(Releases.parse(Releases.cache(best)!), best);
    expect(Releases.parse('[]'), isNull);
    expect(() => Releases.parse('{}'), throwsFormatException);
  });

  testWidgets(
    'new build banner opens only the validated GitHub tag, manual check and cache work',
    (t) async {
      const channel = MethodChannel('castskip/control');
      final calls = <MethodCall>[];
      var requests = 0;
      final control = Control(
        fetchRelease: () async {
          requests++;
          return Releases.parse(jsonEncode([release(1003)]));
        },
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            if (call.method == 'restore') {
              return {
                'settings': {},
                'app': {'version': '0.3.0', 'build': 1002},
              };
            }
            return null;
          });
      await t.pumpWidget(CastSkipApp(control: control));
      await t.pumpAndSettle();
      expect(find.text('CastSkip 0.4.0 beschikbaar'), findsOneWidget);
      expect(calls.any((call) => call.method == 'updateCache'), isTrue);
      await t.tap(find.text('CastSkip 0.4.0 beschikbaar'));
      await t.pumpAndSettle();
      expect(calls.last.method, 'openLink');
      expect(calls.last.arguments, 'v0.4.0-build.1003');
      await control.restore();
      expect(requests, 1);
      await control.checkUpdates();
      expect(requests, 2);
    },
  );

  testWidgets(
    'disabled automatic checks, equal versions and offline fallback',
    (t) async {
      var requests = 0;
      final control = Control(
        fetchRelease: () async {
          if (++requests == 2) throw const FormatException('private');
          return Releases.parse(jsonEncode([release(1003)]));
        },
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(control.channel, (call) async {
            if (call.method == 'restore') {
              return {
                'settings': {},
                'app': {
                  'version': '0.4.0',
                  'build': 1003,
                  'autoUpdates': false,
                },
              };
            }
            return null;
          });
      await control.restore();
      expect(requests, 0);
      await control.checkUpdates();
      expect(control.newer, isNull);
      expect(control.updateMessage, contains('nieuwste'));
      await control.checkUpdates();
      expect(control.updateMessage, contains('mislukt'));
      expect(control.updateMessage, isNot(contains('private')));
      control.dispose();
    },
  );
}
