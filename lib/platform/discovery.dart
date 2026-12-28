import 'package:flutter/services.dart';

import '../monitor/model.dart';

typedef CastDevice = ({String name, String ip});

List<CastDevice> castDevices(List<Object?> items) {
  final unique = <String, CastDevice>{};
  for (final item in items) {
    if (item case {'ip': final String ip, 'name': final String name}) {
      if (!Settings.validIp(ip)) continue;
      final label = name
          .replaceAll(RegExp(r'[\x00-\x1F\u202A-\u202E\u2066-\u2069]'), '')
          .trim();
      unique[ip] = (name: label.isEmpty ? 'Chromecast' : label, ip: ip);
    }
  }
  return unique.values.toList()
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
}

class Discovery {
  Discovery(this.channel);
  final MethodChannel channel;

  Future<List<CastDevice>> search() async {
    final results = await channel
        .invokeListMethod<Object?>('discover')
        .timeout(const Duration(seconds: 9));
    return castDevices(results ?? []);
  }

  Future<void> cancel() async {
    try {
      await channel.invokeMethod('cancelDiscovery');
    } on PlatformException {
      /* The native timeout will also stop discovery. */
    } on MissingPluginException {
      /* The activity already detached. */
    }
  }
}
