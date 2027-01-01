import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../monitor/model.dart';
import '../monitor/monitor.dart';
import 'releases.dart';

Future<void> runWorker() async {
  WidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('castskip/worker');
  final remaining = await channel.invokeListMethod<int>('cooldowns') ?? [];
  final monitor = Monitor(
    (state) {
      unawaited(channel.invokeMethod<void>('state', state.toMap()));
    },
    initialCooldowns: [
      for (final value in remaining) Duration(milliseconds: value),
    ],
    onReload: () => unawaited(channel.invokeMethod<void>('reloadAttempt')),
  );
  channel.setMethodCallHandler((call) async {
    switch (call.method) {
      case 'networkRestored':
        monitor.networkRestored();
      case 'visible':
        monitor.visible(call.arguments == true);
      case 'media':
        return monitor.media(call.arguments as Map);
      case 'configure':
        monitor.configure(Settings.from(call.arguments as Map));
      case 'skip':
        await monitor.skip(call.arguments as int);
      case 'stop':
        monitor.stop();
    }
  });
  final config = await channel.invokeMapMethod('ready');
  if (config != null) {
    if (config['restored'] == true) monitor.serviceRestored();
    monitor.visible(config['mediaVisible'] == true);
    monitor.start(Settings.from(config));
  }
}

/// UI proxy only. Android owns the monitor even if this controller is disposed.
class Control extends ChangeNotifier {
  Control({
    this.channel = const MethodChannel('castskip/control'),
    this.fetchRelease = Releases.fetch,
  }) {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'state') {
        _revision++;
        state = Snapshot.from(call.arguments as Map);
        _notify();
      }
    });
  }
  final MethodChannel channel;
  final Future<Release?> Function() fetchRelease;
  int build = 0;
  String version = '';
  Release? newer;
  String? updateMessage;
  bool checking = false, autoUpdates = true;
  int _checkedAt = 0;
  bool? batteryOptimized;
  bool backgroundRestricted = false;
  void _app(Map data) {
    batteryOptimized = data['batteryOptimized'] as bool?;
    backgroundRestricted = data['backgroundRestricted'] == true;
    if (build == 0) {
      version = data['version'] as String? ?? '';
      build = data['build'] as int? ?? 0;
      autoUpdates = data['autoUpdates'] != false;
      _checkedAt = data['lastCheck'] as int? ?? 0;
      final cached = data['latest'];
      if (cached is String) {
        try {
          final latest = Releases.parse(cached);
          if (Releases.newer(latest, version, build)) newer = latest;
        } on FormatException {
          _checkedAt = 0;
        }
      }
    }
    final elapsed = DateTime.now().millisecondsSinceEpoch - _checkedAt;
    if (build > 0 &&
        autoUpdates &&
        (elapsed < 0 || elapsed >= const Duration(hours: 6).inMilliseconds)) {
      unawaited(checkUpdates());
    }
  }

  Future<void> checkUpdates() async {
    if (checking || _disposed || build < 1) return;
    checking = true;
    updateMessage = null;
    _checkedAt = DateTime.now().millisecondsSinceEpoch;
    _notify();
    try {
      final result = await fetchRelease();
      if (_disposed) return;
      if (result == null) throw const FormatException('Geen APK');
      newer = Releases.newer(result, version, build) ? result : null;
      updateMessage = newer == null ? 'Je hebt de nieuwste build.' : null;
    } catch (_) {
      updateMessage =
          'Controleren is mislukt. Probeer later opnieuw of open GitHub.';
    } finally {
      if (!_disposed) {
        checking = false;
        _notify();
        try {
          await channel.invokeMethod('updateCache', Releases.cache(newer));
        } on PlatformException {
          // A cache write must not interrupt playback.
        } on MissingPluginException {
          // Activity detached.
        }
      }
    }
  }

  Future<void> toggleUpdates(bool value) => _act(() async {
    await channel.invokeMethod('autoUpdates', value);
    autoUpdates = value;
    if (value) unawaited(checkUpdates());
  });

  Future<void> openLink(String link) => _act(() async {
    await channel.invokeMethod('openLink', link);
  });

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
      if (data?['app'] case final Map app) _app(app);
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
    if (offer != null && settings.fullControls) {
      await channel.invokeMethod('skip', offer);
    }
  });
  Future<void> media(int revision, MediaKey key, [Object? value]) =>
      _act(() async {
        if (!settings.fullControls || state.media?.revision != revision) return;
        final accepted = await channel
            .invokeMethod<bool>('media', {
              'key': key.name,
              'revision': revision,
              'value': value,
            })
            .timeout(const Duration(seconds: 12));
        if (accepted != true) {
          error = key == MediaKey.reload
              ? 'Herladen niet uitgevoerd of niet bevestigd. Controleer het logboek en de tv.'
              : 'De afspeelstatus is gewijzigd of de ontvanger is bezet. Probeer het opnieuw.';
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
