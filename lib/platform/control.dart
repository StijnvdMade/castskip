import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../monitor/model.dart';
import '../monitor/monitor.dart';

Future<void> runWorker() async {
  WidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('castskip/worker');
  final remaining = await channel.invokeMethod<int>('cooldown') ?? 0;
  final monitor = Monitor(
    (state) {
      unawaited(channel.invokeMethod<void>('state', state.toMap()));
    },
    initialCooldown: Duration(milliseconds: remaining),
    onReload: () => unawaited(channel.invokeMethod<void>('reloadAttempt')),
  );
  channel.setMethodCallHandler((call) async {
    switch (call.method) {
      case 'configure':
        monitor.configure(Settings.from(call.arguments as Map));
      case 'skip':
        await monitor.skip(call.arguments as int);
      case 'stop':
        monitor.stop();
    }
  });
  final config = await channel.invokeMapMethod('ready');
  if (config != null) monitor.start(Settings.from(config));
}

/// UI proxy only. Android owns the monitor even if this controller is disposed.
class Control extends ChangeNotifier {
  Control({this.channel = const MethodChannel('castskip/control')}) {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'state') {
        _revision++;
        state = Snapshot.from(call.arguments as Map);
        _notify();
      }
    });
  }
  final MethodChannel channel;
  Settings settings = const Settings();
  Snapshot state = const Snapshot();
  bool loading = true, busy = false, needsPermission = false;
  bool _disposed = false;
  int _revision = 0;
  String? error;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> restore() async {
    final revision = _revision;
    try {
      final data = await channel
          .invokeMapMethod('restore')
          .timeout(const Duration(seconds: 5));
      if (revision == _revision && !busy) {
        settings = Settings.from(data!['settings'] as Map);
        state = data['state'] == null
            ? const Snapshot()
            : Snapshot.from(data['state'] as Map);
      }
    } catch (_) {
      error = 'Android-instellingen konden niet worden gelezen.';
    } finally {
      loading = false;
      _notify();
    }
  }

  Future<void> _act(Future<void> Function() task) async {
    if (busy || loading) return;
    busy = true;
    error = null;
    _revision++;
    _notify();
    try {
      await task().timeout(const Duration(seconds: 60));
    } catch (_) {
      error = 'Android kon deze actie niet uitvoeren. Probeer het opnieuw.';
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<void> save(Settings next) => _act(() async {
    if (!Settings.validIp(next.ip)) {
      error = 'Voer een geldig privé-IP-adres in.';
      return;
    }
    await channel.invokeMethod('save', next.toMap());
    settings = next;
  });

  Future<void> start() => _act(() async {
    if (state.running) return;
    needsPermission = await channel.invokeMethod<bool>('permission') != true;
    if (needsPermission) {
      error = 'Sta meldingen toe om de monitor te bedienen vanuit de melding.';
      return;
    }
    if (_disposed) return;
    await channel.invokeMethod('start');
    if (!state.running) {
      state = const Snapshot(
        phase: Phase.connecting,
        detail: 'De achtergrondservice start.',
      );
    }
  });
  Future<void> stop() => _act(() async {
    await channel.invokeMethod('stop');
  });
  Future<void> skip() => _act(() async {
    final offer = state.offer;
    if (offer != null && !settings.diagnosis) {
      await channel.invokeMethod('skip', offer);
    }
  });
  Future<void> openSettings() => _act(() async {
    await channel.invokeMethod('settings');
  });
  @override
  void dispose() {
    _disposed = true;
    channel.setMethodCallHandler(null);
    super.dispose();
  }
}
