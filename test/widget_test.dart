import 'package:castskip/monitor/model.dart';
import 'package:castskip/platform/control.dart';
import 'package:castskip/ui/home.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const channel = MethodChannel('castskip/control');
  final calls = <MethodCall>[];
  late Settings settings;
  late Snapshot initial;
  late bool permission;
  late List<Object?> devices;

  Future<Control> launch(
    WidgetTester t, {
    Size size = const Size(412, 900),
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    addTearDown(t.view.reset);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          switch (call.method) {
            case 'restore':
              return {'settings': settings.toMap(), 'state': initial.toMap()};
            case 'media':
              return true;
            case 'discover':
              return devices;
            case 'permission':
              return permission;
            case 'save':
              settings = Settings.from(call.arguments as Map);
          }
          return null;
        });
    final control = Control();
    await t.pumpWidget(CastSkipApp(control: control));
    await t.pumpAndSettle();
    return control;
  }

  Future<void> update(WidgetTester t, Snapshot state) async {
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall('state', state.toMap())),
          (_) {},
        );
    await t.pump();
  }

  setUp(() {
    calls.clear();
    settings = const Settings();
    initial = const Snapshot();
    permission = true;
    devices = [];
  });

  testWidgets(
    'service restoration is opt-in and saved with existing settings',
    (t) async {
      settings = const Settings(
        reload: true,
        sponsorBlock: true,
        autoplay: true,
      );
      expect(Settings.from({}).restoreMonitor, isFalse);
      await launch(t);
      await t.tap(find.byTooltip('Instellingen'));
      await t.pumpAndSettle();
      final option = find.text('Monitor herstellen');
      await t.ensureVisible(option);
      await t.pumpAndSettle();
      await t.tap(option);
      await t.pumpAndSettle();
      expect(settings.restoreMonitor, isTrue);
      expect(
        settings.reload && settings.sponsorBlock && settings.autoplay,
        isTrue,
      );
      expect(calls.where((call) => call.method == 'start'), isEmpty);
    },
  );

  testWidgets(
    'invalid IP is rejected, keyboard edit is saved on a small device',
    (t) async {
      await launch(t, size: const Size(320, 600));
      await t.tap(find.text('Chromecast'));
      await t.pumpAndSettle();
      t.view.viewInsets = const FakeViewPadding(bottom: 230);
      addTearDown(t.view.resetViewInsets);
      await t.enterText(find.byType(TextFormField), '10.1.');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(find.textContaining('geldig privé-adres'), findsOneWidget);
      expect(calls.where((e) => e.method == 'save'), isEmpty);
      await t.enterText(find.byType(TextFormField), '192.168.0.4');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(settings.ip, '192.168.0.4');
      expect(find.text(settings.ip), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'manual reload and skip use different controls on a compact device',
    (t) async {
      initial = const Snapshot(
        phase: Phase.monitoring,
        media: MediaStatus(revision: 17, hasVideo: true, ad: true),
      );
      await launch(t, size: const Size(320, 640));
      expect(settings.reload, isFalse);
      await t.ensureVisible(find.text('Video herladen'));
      await t.pumpAndSettle();
      expect(find.textContaining('wachtrij wijzigen'), findsOneWidget);
      await t.tap(find.text('Video herladen'));
      await t.pumpAndSettle();
      expect(calls.last.method, 'media');
      expect(calls.last.arguments, {
        'revision': 17,
        'key': 'reload',
        'value': null,
      });
      expect(calls.where((c) => c.method == 'skip'), isEmpty);
      await update(
        t,
        const Snapshot(
          phase: Phase.monitoring,
          media: MediaStatus(
            revision: 18,
            ad: true,
            reloadIssue: 'Geen betrouwbare videopositie.',
          ),
        ),
      );
      await t.ensureVisible(find.text('Video herladen'));
      await t.pumpAndSettle();
      await t.tap(find.text('Video herladen'));
      expect(find.text('Geen betrouwbare videopositie.'), findsOneWidget);
      expect(calls.where((c) => c.method == 'media'), hasLength(1));
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('notification denial blocks start and shows settings', (t) async {
    permission = false;
    await launch(t);
    await t.tap(find.text('Start monitor'));
    await t.pumpAndSettle();
    expect(calls.map((e) => e.method), isNot(contains('start')));
    expect(find.text('Open instellingen'), findsOneWidget);
  });
  testWidgets(
    'start, available notification, manual offer and Stop state from service',
    (t) async {
      await launch(t);
      await t.tap(find.text('Skipknop gebruiken'));
      expect(calls.map((e) => e.method), isNot(contains('skip')));
      await t.tap(find.text('Start monitor'));
      await t.pump();
      expect(calls.map((e) => e.method), contains('start'));
      await update(t, const Snapshot(phase: Phase.available, offer: 7));
      await t.tap(find.text('Skipknop gebruiken'));
      await t.pump();
      expect(calls.last.method, 'skip');
      expect(calls.last.arguments, 7);
      await update(t, const Snapshot(phase: Phase.sent, sent: 1));
      expect(find.text('1'), findsOneWidget);
      expect(find.text('Tv-bevestiging onbekend'), findsOneWidget);
      await t.tap(find.text('Stop monitor'));
      await t.pump();
      expect(calls.last.method, 'stop');
      await update(t, const Snapshot());
      expect(find.text('Start monitor'), findsOneWidget);
    },
  );
  testWidgets(
    'reattaches without starting duplicate, diagnosis disables automation',
    (t) async {
      initial = const Snapshot(
        phase: Phase.monitoring,
        sent: 4,
        log: ['10:30:45  Verbonden'],
      );
      settings = const Settings(automatic: true, theme: Appearance.dark);
      await launch(t);
      expect(find.text('Stop monitor'), findsOneWidget);
      expect(find.text('10:30:45  Verbonden'), findsOneWidget);
      expect(calls.map((c) => c.method), ['restore']);
      await t.tap(find.text('Diagnosemodus'));
      await t.pumpAndSettle();
      expect(settings.diagnosis, isTrue);
      expect(settings.automatic, isFalse);
      expect(find.text('Uit tijdens diagnose'), findsOneWidget);
    },
  );
  testWidgets('wide layout, dark theme and larger text', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await launch(t, size: const Size(900, 480));
    await t.tap(find.byTooltip('Instellingen'));
    await t.pumpAndSettle();
    await t.tap(find.text('Donker'));
    await t.pumpAndSettle();
    expect(settings.theme, Appearance.dark);
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'discovery offers LAN devices once and saves only the selection',
    (t) async {
      devices = [
        {'name': 'Keuken', 'ip': '192.168.1.3'},
        {'name': 'Keuken', 'ip': '192.168.1.3'},
        {'name': 'Slaapkamer', 'ip': '10.0.0.14'},
        {'name': 'Ongeldig', 'ip': '8.8.8.8'},
        null,
      ];
      await launch(t);
      await t.tap(find.text('Chromecast zoeken'));
      await t.pumpAndSettle();
      expect(find.text('Keuken'), findsOneWidget);
      expect(find.text('Ongeldig'), findsNothing);
      expect(settings.ip, '10.0.0.2');
      await t.tap(find.text('Slaapkamer'));
      await t.pumpAndSettle();
      expect(settings.ip, '10.0.0.14');
      expect(find.text('10.0.0.14'), findsOneWidget);
      expect(calls.map((e) => e.method), contains('cancelDiscovery'));
    },
  );
  testWidgets('empty search can be cancelled without changing the saved IP', (
    t,
  ) async {
    await launch(t, size: const Size(320, 600));
    await t.ensureVisible(find.text('Chromecast zoeken'));
    await t.tap(find.text('Chromecast zoeken'));
    await t.pumpAndSettle();
    expect(find.textContaining('Geen Chromecast gevonden'), findsOneWidget);
    await t.tap(find.text('Annuleren'));
    await t.pumpAndSettle();
    expect(calls.map((c) => c.method), isNot(contains('save')));
  });
  testWidgets(
    'experimental options persist and allow changing delay and categories',
    (t) async {
      await launch(t);
      await t.ensureVisible(find.text('Afspeelopties'));
      await t.tap(find.text('Afspeelopties'));
      await t.pumpAndSettle();
      expect(settings.needsPlayback, isFalse);
      await t.tap(find.text('Herlaadtruc bij reclame'));
      await t.pumpAndSettle();
      expect(settings.reload, isTrue);
      await t.tap(find.text('2 s').hitTestable());
      await t.pumpAndSettle();
      await t.tap(find.text('3 s').hitTestable().last);
      await t.pumpAndSettle();
      expect(settings.delay, 3);
      await t.ensureVisible(find.text('1 poging').hitTestable());
      await t.tap(find.text('1 poging').hitTestable());
      await t.pumpAndSettle();
      await t.tap(find.text('3 pogingen').hitTestable().last);
      await t.pumpAndSettle();
      expect(settings.attempts, 3);
      await t.ensureVisible(find.text('SponsorBlock'));
      await t.pumpAndSettle();
      await t.tap(find.text('SponsorBlock'));
      await t.pumpAndSettle();
      expect(settings.sponsorBlock, isTrue);
      await t.ensureVisible(find.text('Intro'));
      await t.pumpAndSettle();
      await t.tap(find.text('Intro'));
      await t.pumpAndSettle();
      expect(settings.categories, {
        SegmentCategory.sponsor,
        SegmentCategory.intro,
      });
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'media controls on a compact screen, seek and volume send once on release',
    (t) async {
      initial = const Snapshot(
        phase: Phase.monitoring,
        media: MediaStatus(
          revision: 12,
          hasVideo: true,
          seconds: 37,
          duration: 123,
          playing: false,
          volume: (level: .45, muted: false),
        ),
      );
      await launch(t, size: const Size(320, 800));
      expect(find.text('0:37 / 2:03'), findsOneWidget);
      expect(find.text('45%'), findsOneWidget);
      await t.tap(find.byTooltip('Afspelen'));
      await t.pumpAndSettle();
      expect(calls.last.arguments, {
        'revision': 12,
        'key': 'play',
        'value': null,
      });
      await t.tap(find.byTooltip('10 seconden vooruit'));
      await t.pumpAndSettle();
      expect(calls.last.arguments, {
        'revision': 12,
        'key': 'seek',
        'value': 47.0,
      });
      await t.tap(find.byTooltip('Dempen'));
      await t.pumpAndSettle();
      expect(calls.last.arguments, {
        'revision': 12,
        'key': 'mute',
        'value': true,
      });
      for (final (index, key) in [(0, 'seek'), (1, 'volume')]) {
        final slider = find.byType(Slider).at(index);
        await t.ensureVisible(slider);
        final total = calls.length;
        await t.drag(slider, const Offset(22, 0));
        await t.pumpAndSettle();
        expect(calls.length, total + 1);
        expect(calls.last.arguments['key'], key);
      }
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('no time controls during ads, volume remains available', (
    t,
  ) async {
    initial = const Snapshot(
      phase: Phase.monitoring,
      media: MediaStatus(
        revision: 2,
        hasVideo: true,
        ad: true,
        volume: (level: .4, muted: true),
      ),
    );
    await launch(t);
    expect(find.byTooltip('Afspelen'), findsNothing);
    expect(find.byTooltip('Geluid aan'), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
  });
  testWidgets('settings expose author and GitHub links', (t) async {
    await launch(t);
    await t.tap(find.byTooltip('Instellingen'));
    await t.pumpAndSettle();
    for (final (title, link) in [
      ('GitHub-repository', 'repo'),
      ('Alle releases en APK’s', 'releases'),
      ('Stijn van der Made · LinkedIn', 'linkedin'),
    ]) {
      final target = find.text(title);
      await t.ensureVisible(target);
      await t.pumpAndSettle();
      await t.tap(target);
      await t.pumpAndSettle();
      expect(calls.last.method, 'openLink');
      expect(calls.last.arguments, link);
    }
  });

  testWidgets('title is limited to two lines on a compact screen', (t) async {
    const title =
        'Een lange videotitel — wandelend langs alle grachten, kanalen en bruggen van Amsterdam in de vroege ochtend';
    initial = const Snapshot(
      phase: Phase.monitoring,
      media: MediaStatus(
        title: title,
        revision: 1,
        hasVideo: true,
        playing: false,
        seconds: 20,
        duration: 160,
      ),
    );
    await launch(t, size: const Size(320, 740));
    expect(t.widget<Text>(find.text(title)).maxLines, 2);
    expect(find.byTooltip('Afspelen'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'autoplay switch persists, tablet mode retains preferences and hides unrelated controls',
    (t) async {
      settings = const Settings(automatic: true, theme: Appearance.dark);
      initial = const Snapshot(
        phase: Phase.monitoring,
        media: MediaStatus(
          title: 'Reis door Nederland',
          revision: 4,
          hasVideo: true,
          playing: false,
          seconds: 25,
          duration: 145,
        ),
      );
      await launch(t, size: const Size(1024, 720));
      await t.tap(find.byTooltip('Instellingen'));
      await t.pumpAndSettle();
      await t.tap(find.text('Autoplay'));
      await t.pumpAndSettle();
      expect(settings.autoplayEnabled, isTrue);
      await t.tap(find.text('Alleen SponsorBlock'));
      await t.pumpAndSettle();
      expect(settings.sponsorOnly, isTrue);
      expect(settings.segmentsEnabled, isTrue);
      expect(settings.autoplayEnabled, isFalse);
      Navigator.of(t.element(find.text('Instellingen'))).pop();
      await t.pumpAndSettle();
      for (final label in [
        'Automatisch overslaan',
        'Skipknop gebruiken',
        'Diagnosemodus',
        'Logboek',
        'Afspeelopties',
      ]) {
        expect(find.text(label), findsNothing);
      }
      expect(find.byTooltip('Afspelen'), findsNothing);
      expect(find.text('Reis door Nederland'), findsOneWidget);
      await t.tap(find.text('Intro'));
      await t.pumpAndSettle();
      expect(settings.categories, contains(SegmentCategory.intro));
      await t.tap(find.byTooltip('Modus wijzigen'));
      await t.pumpAndSettle();
      await t.tap(find.text('Alleen SponsorBlock').hitTestable().last);
      await t.pumpAndSettle();
      expect(settings.sponsorOnly, isFalse);
      expect(settings.autoplayEnabled, isTrue);
      expect(settings.automatic, isTrue);
      expect(t.takeException(), isNull);
    },
  );
}
