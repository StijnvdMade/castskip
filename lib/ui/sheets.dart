import 'package:material_ui/material_ui.dart';

import '../monitor/model.dart';
import '../platform/control.dart';
import 'playback_options.dart';
import 'updates.dart';

Future<void> editIp(BuildContext context, Control control) async {
  final value = await showDialog<String>(
    context: context,
    builder: (_) => _AddressDialog(control.settings.ip, control.state.running),
  );
  if (value != null && context.mounted) {
    await control.save(control.settings.copyWith(ip: value));
  }
}

class _AddressDialog extends StatefulWidget {
  const _AddressDialog(this.ip, this.running);
  final String ip;
  final bool running;
  @override
  State<_AddressDialog> createState() => _AddressDialogState();
}

class _AddressDialogState extends State<_AddressDialog> {
  final form = GlobalKey<FormState>();
  late String ip = widget.ip;
  void submit() {
    if (form.currentState!.validate()) Navigator.of(context).pop(ip.trim());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Chromecast-adres'),
    content: Form(
      key: form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.running ? 'Na opslaan maakt de monitor opnieuw verbinding.' : 'Gebruik het privé-IP-adres van je eigen Chromecast op hetzelfde netwerk.',
          ),
          const SizedBox(height: 18),
          TextFormField(
            initialValue: widget.ip,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.done,
            onChanged: (value) => ip = value,
            onFieldSubmitted: (_) => submit(),
            decoration: const InputDecoration(
              labelText: 'IPv4-adres',
              hintText: '10.0.0.2',
              errorMaxLines: 3,
              border: OutlineInputBorder(),
            ),
            validator: (value) => Settings.validIp(value?.trim() ?? '')
                ? null
                : 'Gebruik een geldig privé-adres, zoals 10.0.0.2.',
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuleren'),
      ),
      FilledButton(onPressed: submit, child: const Text('Opslaan')),
    ],
  );
}

Future<void> showPreferences(BuildContext context, Control control) =>
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: ListenableBuilder(
            listenable: control,
            builder: (context, _) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Instellingen',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 22),
                  const Text(
                    'Weergave',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final e in Appearance.values)
                        ChoiceChip(
                          label: Text(switch (e) {
                            Appearance.system => 'Systeem',
                            Appearance.light => 'Licht',
                            Appearance.dark => 'Donker',
                          }),
                          selected: control.settings.theme == e,
                          onSelected: control.busy
                              ? null
                              : (_) => control.save(
                                  control.settings.copyWith(theme: e),
                                ),
                        ),
                    ],
                  ),
                  const Divider(height: 34),
                  PlaybackOptions(control),
                  const Divider(height: 34),
                  const Text(
                    'Achtergrondactiviteit',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Monitor herstellen'),
                    subtitle: const Text(
                      'Android mag de actieve monitor na procesverlies opnieuw starten. Geldt vanaf de volgende start van de monitor.',
                    ),
                    value: control.settings.restoreMonitor,
                    onChanged: control.busy
                        ? null
                        : (value) => control.save(
                            control.settings.copyWith(restoreMonitor: value),
                          ),
                  ),
                  if (control.backgroundRestricted ||
                      control.batteryOptimized != null)
                    Text(
                      control.backgroundRestricted
                          ? 'Android beperkt de achtergrondactiviteit.'
                          : control.batteryOptimized!
                          ? 'Android-batterijoptimalisatie is actief.'
                          : 'CastSkip is vrijgesteld van Android-batterijoptimalisatie.',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  const SizedBox(height: 6),
                  const Text(
                    'Sta op OxygenOS onder Batterijgebruik achtergrondactiviteit toe. Houd meldingen aan voor de stopknop. De monitor kan extra batterij gebruiken.',
                  ),
                  TextButton.icon(
                    onPressed: control.openSettings,
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('Android-instellingen'),
                  ),
                  const Divider(height: 30),
                  AboutCastSkip(control),
                  const Divider(height: 30),
                  const Text(
                    'CastSkip gebruikt de experimentele YouTube Lounge-API. Instellingen en de updatecontrole blijven lokaal bewaard. Een verzonden verzoek bevestigt geen skip op de tv.',
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
