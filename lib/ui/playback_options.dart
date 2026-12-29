import 'package:material_ui/material_ui.dart';

import '../monitor/model.dart';
import '../platform/control.dart';

class PlaybackOptions extends StatelessWidget {
  const PlaybackOptions(this.control, {super.key});
  final Control control;

  @override
  Widget build(BuildContext context) {
    final settings = control.settings;
    final enabled = !settings.diagnosis && !control.busy;
    final color = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (settings.diagnosis)
          Text(
            'Diagnosemodus is actief. Zet deze uit om de extra functies te gebruiken.',
            style: TextStyle(color: color.primary),
          ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('Herlaadtruc bij reclame'),
          subtitle: const Text('Experimenteel'),
          value: settings.reload,
          onChanged: enabled
              ? (value) => control.save(settings.copyWith(reload: value))
              : null,
        ),
        const Text(
          'Herlaadt bij actieve reclame dezelfde video op de laatst bekende positie. YouTube kan de wachtrij wijzigen of opnieuw reclame tonen.',
        ),
        if (settings.reload) ...[
          const SizedBox(height: 14),
          DropdownButtonFormField<int>(
            initialValue: settings.delay,
            decoration: const InputDecoration(
              labelText: 'Wachttijd voor herladen',
              prefixIcon: Icon(Icons.timer_outlined),
              border: OutlineInputBorder(),
            ),
            items: [
              for (final delay in Settings.delays)
                DropdownMenuItem(value: delay, child: Text('$delay s')),
            ],
            onChanged: !enabled
                ? null
                : (value) {
                    if (value != null) {
                      control.save(settings.copyWith(delay: value));
                    }
                  },
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<int>(
            initialValue: settings.attempts,
            decoration: const InputDecoration(
              labelText: 'Maximaal aantal pogingen',
              prefixIcon: Icon(Icons.repeat_rounded),
              border: OutlineInputBorder(),
            ),
            items: [
              for (var n = 1; n <= Settings.maxAttempts; n++)
                DropdownMenuItem(
                  value: n,
                  child: Text(n == 1 ? '1 poging' : '$n pogingen'),
                ),
            ],
            onChanged: !enabled
                ? null
                : (value) {
                    if (value != null) {
                      control.save(settings.copyWith(attempts: value));
                    }
                  },
          ),
          const SizedBox(height: 10),
          const Text(
            'Vanaf het begin van de reclame, ook zonder skipgegevens. Je kunt de tijd tijdens het kijken aanpassen. De limiet geldt per reclameblok én per minuut. Een volgende poging vereist opnieuw een actief reclamesignaal en minimaal 3 seconden tussenruimte. Bij een te vroege hervatting kan CastSkip de positie eenmaal corrigeren. Een bekende afspeellijst wordt meegegeven.',
          ),
        ],
        const Divider(height: 30),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('SponsorBlock'),
          subtitle: const Text('Segmenten in de video overslaan'),
          value: settings.sponsorBlock,
          onChanged: enabled
              ? (value) => control.save(settings.copyWith(sponsorBlock: value))
              : null,
        ),
        const Text(
          'Na inschakelen ontvangt sponsor.ajay.app je IP-adres, de gekozen categorieën en de eerste vijf tekens van een hash van de video-ID.',
        ),
        if (settings.sponsorBlock) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              for (final category in SegmentCategory.values)
                FilterChip(
                  label: Text(category.label),
                  selected: settings.categories.contains(category),
                  onSelected: !enabled
                      ? null
                      : (selected) {
                          final next = settings.categories.toSet();
                          if (selected) {
                            next.add(category);
                          } else {
                            next.remove(category);
                          }
                          control.save(settings.copyWith(categories: next));
                        },
                ),
            ],
          ),
          if (settings.categories.isEmpty)
            const Text('Kies minstens één categorie om segmenten op te halen.'),
        ],
        const SizedBox(height: 8),
        Text(
          'Segmenten van SponsorBlock · CC BY-NC-SA 4.0',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}
