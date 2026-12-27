import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'background_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterForegroundTask.initCommunicationPort();
  runApp(const CastSkipApp());
}

class CastSkipApp extends StatelessWidget {
  const CastSkipApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CastSkip',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.red),
        useMaterial3: true,
      ),
      home: const CastSkipHomePage(),
    );
  }
}

class CastSkipHomePage extends StatefulWidget {
  const CastSkipHomePage({super.key});

  @override
  State<CastSkipHomePage> createState() => _CastSkipHomePageState();
}

class _CastSkipHomePageState extends State<CastSkipHomePage> {
  final _ipController = TextEditingController(text: defaultChromecastIp);
  final List<String> _logs = <String>[];

  bool _serviceRunning = false;
  bool _batteryIgnored = false;
  String _state = 'stopped';
  String _message = 'Monitoring staat uit';
  int _skipCount = 0;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'castskip_monitor',
        channelName: 'CastSkip monitoring',
        channelDescription:
            'Keeps the Chromecast YouTube ad monitor active in the background.',
        onlyAlertOnce: true,
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        autoRunOnBoot: false,
        autoRunOnMyPackageReplaced: false,
        allowWakeLock: true,
        allowWifiLock: true,
        stopWithTask: false,
      ),
    );

    final storedIp =
        await FlutterForegroundTask.getData<String>(key: ipStorageKey);
    final running = await FlutterForegroundTask.isRunningService;
    final ignored = Platform.isAndroid
        ? await FlutterForegroundTask.isIgnoringBatteryOptimizations
        : true;

    FlutterForegroundTask.addTaskDataCallback(_onTaskData);

    if (!mounted) return;
    setState(() {
      if (storedIp != null && storedIp.isNotEmpty) {
        _ipController.text = storedIp;
      }
      _serviceRunning = running;
      _batteryIgnored = ignored;
      if (running) {
        _state = 'running';
        _message = 'Achtergrondservice draait';
      }
    });
  }

  void _onTaskData(Object data) {
    if (data is! Map) {
      return;
    }

    final map = Map<String, dynamic>.from(data);
    final state = map['state']?.toString() ?? _state;
    final message = map['message']?.toString() ?? _message;
    final skipCount = map['skipCount'];
    final time = map['time']?.toString();

    if (!mounted) return;
    setState(() {
      _state = state;
      _message = message;
      if (skipCount is num) {
        _skipCount = skipCount.toInt();
      }

      final stamp = time != null && time.length >= 19
          ? time.substring(11, 19)
          : TimeOfDay.now().format(context);
      _logs.insert(0, '$stamp  $state — $message');
      if (_logs.length > 18) {
        _logs.removeRange(18, _logs.length);
      }
    });
  }

  bool _validIpv4(String value) {
    final parts = value.split('.');
    if (parts.length != 4) return false;
    return parts.every((part) {
      final n = int.tryParse(part);
      return n != null && n >= 0 && n <= 255 && part == '$n';
    });
  }

  Future<void> _saveIp() async {
    final ip = _ipController.text.trim();
    if (!_validIpv4(ip)) {
      _snack('Voer een geldig IPv4-adres in.');
      return;
    }

    await FlutterForegroundTask.saveData(key: ipStorageKey, value: ip);
    if (_serviceRunning) {
      FlutterForegroundTask.sendDataToTask(<String, dynamic>{
        'command': 'reconnect',
        'ip': ip,
      });
    }
    _snack('Chromecast-IP opgeslagen: $ip');
  }

  Future<void> _startService() async {
    await _saveIp();
    final ip = _ipController.text.trim();
    if (!_validIpv4(ip)) return;

    final permission = await FlutterForegroundTask.checkNotificationPermission();
    if (permission != NotificationPermission.granted) {
      await FlutterForegroundTask.requestNotificationPermission();
    }

    final result = await FlutterForegroundTask.startService(
      serviceId: 31082,
      serviceTypes: const <ForegroundServiceTypes>[
        ForegroundServiceTypes.connectedDevice,
      ],
      notificationTitle: 'CastSkip • starten',
      notificationText: 'Verbinden met Chromecast $ip…',
      notificationButtons: const <NotificationButton>[
        NotificationButton(id: 'skip', text: 'Skip ad'),
        NotificationButton(id: 'stop', text: 'Stop'),
      ],
      callback: foregroundStartCallback,
    );

    final running = await FlutterForegroundTask.isRunningService;
    if (!mounted) return;
    setState(() {
      _serviceRunning = running;
      _state = running ? 'starting' : 'error';
      _message = running
          ? 'Service gestart; zoeken naar bestaande YouTube Cast-sessie…'
          : 'Service kon niet starten: $result';
    });
  }

  Future<void> _stopService() async {
    await FlutterForegroundTask.stopService();
    if (!mounted) return;
    setState(() {
      _serviceRunning = false;
      _state = 'stopped';
      _message = 'Monitoring staat uit';
    });
  }

  void _skipNow() {
    if (!_serviceRunning) {
      _snack('Start eerst de monitoring.');
      return;
    }
    FlutterForegroundTask.sendDataToTask(<String, dynamic>{
      'command': 'skipNow',
    });
  }

  Future<void> _requestBatteryExemption() async {
    if (!Platform.isAndroid) return;
    final ok = await FlutterForegroundTask.requestIgnoreBatteryOptimization();
    final ignored = await FlutterForegroundTask.isIgnoringBatteryOptimizations;
    if (!mounted) return;
    setState(() => _batteryIgnored = ignored);
    if (!ok && !ignored) {
      await FlutterForegroundTask.openIgnoreBatteryOptimizationSettings();
    }
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  void dispose() {
    FlutterForegroundTask.removeTaskDataCallback(_onTaskData);
    _ipController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return WithForegroundTask(
      child: Scaffold(
        appBar: AppBar(
          title: const Text('CastSkip'),
          actions: <Widget>[
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: Row(
                  children: <Widget>[
                    Icon(
                      _serviceRunning ? Icons.circle : Icons.circle_outlined,
                      size: 12,
                      color: _serviceRunning ? Colors.green : scheme.outline,
                    ),
                    const SizedBox(width: 7),
                    Text(_serviceRunning ? 'Actief' : 'Uit'),
                  ],
                ),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: <Widget>[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('Chromecast', style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _ipController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'IP-adres',
                          hintText: defaultChromecastIp,
                          border: OutlineInputBorder(),
                          prefixIcon: Icon(Icons.cast),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: <Widget>[
                          OutlinedButton.icon(
                            onPressed: _saveIp,
                            icon: const Icon(Icons.save_outlined),
                            label: const Text('Opslaan'),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: _serviceRunning ? _stopService : _startService,
                              icon: Icon(_serviceRunning ? Icons.stop : Icons.play_arrow),
                              label: Text(_serviceRunning ? 'Stop monitoring' : 'Start monitoring'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(_state, style: Theme.of(context).textTheme.titleMedium),
                                const SizedBox(height: 4),
                                Text(_message),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: scheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Text('$_skipCount skips'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.tonalIcon(
                          onPressed: _serviceRunning ? _skipNow : null,
                          icon: const Icon(Icons.skip_next),
                          label: const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Text('Skip ad now'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: ListTile(
                  leading: Icon(_batteryIgnored ? Icons.battery_saver : Icons.battery_alert),
                  title: Text(_batteryIgnored
                      ? 'Batterij-optimalisatie uitgeschakeld voor CastSkip'
                      : 'Sta achtergrondactiviteit toe'),
                  subtitle: const Text(
                    'Voor OxygenOS is dit aan te raden als de service stopt zodra het scherm uitgaat.',
                  ),
                  trailing: _batteryIgnored
                      ? const Icon(Icons.check_circle, color: Colors.green)
                      : TextButton(
                          onPressed: _requestBatteryExemption,
                          child: const Text('Instellen'),
                        ),
                ),
              ),
              const SizedBox(height: 16),
              Text('Log', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              if (_logs.isEmpty)
                Text(
                  'Nog geen events. Start YouTube-casting en daarna de monitoring.',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                )
              else
                ..._logs.map(
                  (line) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: SelectableText(
                      line,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
