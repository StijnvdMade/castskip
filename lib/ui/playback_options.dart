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
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('Alleen SponsorBlock'),
          subtitle: const Text(
            'Eenvoudige weergave voor YouTube Premium. Slaat alleen gekozen videosegmenten over.',
          ),
          value: settings.sponsorOnly,
          onChanged: enabled
              ? (value) => control.save(
                  settings.copyWith(
                    sponsorOnly: value,
                    categories: value && settings.categories.isEmpty
                        ? const {SegmentCategory.sponsor}
                        : settings.categories,
                  ),
                )
              : null,
        ),
        const Divider(height: 22),
        if (settings.diagnosis)
          Text(
            'Diagnosemodus is actief. Zet deze uit om de extra functies te gebruiken.',
            style: TextStyle(color: color.primary),
          ),
        if (!settings.sponsorOnly) ...[
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Herlaadtruc bij reclame'),
            subtitle: const Text('Automatisch herladen · experimenteel'),
            value: settings.reload,
            onChanged: enabled
                ? (value) => control.save(settings.copyWith(reload: value))
                : null,
          ),
          if (settings.reload) ...[
            const Text(
              'Herlaadt dezelfde video op de onthouden positie. YouTube kan de wachtrij wijzigen of opnieuw reclame tonen.',
            ),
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
                labelText: 'Pogingen per minuut',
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
              'Maximaal één automatische poging per reclameblok. De minuutlimiet geldt ook voor handmatig herladen. Bij een onbekende wachtrij kun je zelf kiezen voor Video herladen.',
            ),
          ],
          const Divider(height: 22),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Autoplay'),
            subtitle: const Text(
              'Voeg één YouTube-aanbeveling toe als de wachtrij geen volgende video heeft.',
            ),
            value: settings.autoplay,
            onChanged: enabled
                ? (value) => control.save(settings.copyWith(autoplay: value))
                : null,
          ),
          if (settings.autoplay)
            const Text(
              'Bij een bevestigde lege wachtrij gebruikt CastSkip de aanbeveling van de tv. Ontbreekt die, dan vraagt de app met de video-ID een openbare aanbeveling op bij YouTube. Uitzetten laat toegevoegde video’s staan.',
            ),
          const Divider(height: 22),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('SponsorBlock'),
            subtitle: const Text('Segmenten in de video overslaan'),
            value: settings.sponsorBlock,
            onChanged: enabled
                ? (value) =>
                      control.save(settings.copyWith(sponsorBlock: value))
                : null,
          ),
        ] else
          const Text(
            'Categorieën',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        const Text(
          'Na inschakelen ontvangt sponsor.ajay.app je IP-adres, de gekozen categorieën en de eerste vijf tekens van een hash van de video-ID.',
        ),
        if (settings.sponsorOnly || settings.sponsorBlock) ...[
          const SizedBox(height: 10),
          CategoryChips(control),
          const Text(
            'Segmenten die eindigen in de laatste 3 seconden blijven spelen.',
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

class CategoryChips extends StatelessWidget {
  const CategoryChips(this.control, {super.key});
  final Control control;
  @override
  Widget build(BuildContext context) {
    final settings = control.settings;
    final enabled = !settings.diagnosis && !control.busy;
    return Wrap(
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
                    if (settings.sponsorOnly && next.isEmpty) return;
                    control.save(settings.copyWith(categories: next));
                  },
          ),
      ],
    );
  }
}
