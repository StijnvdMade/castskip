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
  });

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
      await t.tap(find.text('Nu overslaan'));
      expect(calls.map((e) => e.method), isNot(contains('skip')));
      await t.tap(find.text('Start monitor'));
      await t.pump();
      expect(calls.map((e) => e.method), contains('start'));
      await update(t, const Snapshot(phase: Phase.available, offer: 7));
      await t.tap(find.text('Nu overslaan'));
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
}
