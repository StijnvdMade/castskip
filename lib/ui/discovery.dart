import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../platform/control.dart';
import '../platform/discovery.dart';

Future<void> chooseChromecast(BuildContext context, Control control) async {
  final device = await showDialog<CastDevice>(
    context: context,
    builder: (_) => _Picker(Discovery(control.channel), control.state.running),
  );
  if (device != null && context.mounted) {
    await control.save(control.settings.copyWith(ip: device.ip));
  }
}

class _Picker extends StatefulWidget {
  const _Picker(this.discovery, this.running);
  final Discovery discovery;
  final bool running;
  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  late Future<List<CastDevice>> search = widget.discovery.search();

  @override
  void dispose() {
    unawaited(widget.discovery.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<CastDevice>>(
    future: search,
    builder: (context, result) {
      final scanning = result.connectionState != ConnectionState.done;
      final devices = result.data ?? [];
      return AlertDialog(
        title: const Text('Chromecast zoeken'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (scanning) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 18),
              const Text('Zoeken op je lokale netwerk…'),
            ] else if (devices.isEmpty)
              Text(
                result.hasError
                    ? 'Zoeken is mislukt. Controleer je wifi of vul het IP-adres handmatig in.'
                    : 'Geen Chromecast gevonden. Controleer of beide apparaten op dezelfde wifi zitten of voer het IP-adres handmatig in.',
              )
            else ...[
              Text(
                widget.running
                    ? 'Kies je eigen apparaat. De monitor maakt dan opnieuw verbinding.'
                    : 'Kies je eigen apparaat om het adres op te slaan.',
              ),
              for (final device in devices)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.cast_rounded),
                  title: Text(device.name),
                  subtitle: Text(device.ip),
                  onTap: () => Navigator.pop(context, device),
                ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuleren'),
          ),
          if (!scanning)
            TextButton(
              onPressed: () => setState(() {
                search = widget.discovery.search();
              }),
              child: const Text('Opnieuw zoeken'),
            ),
        ],
      );
    },
  );
}
