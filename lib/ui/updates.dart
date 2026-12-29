import 'package:material_ui/material_ui.dart';

import '../platform/control.dart';

class UpdateBanner extends StatelessWidget {
  const UpdateBanner(this.control, {super.key});
  final Control control;
  @override
  Widget build(BuildContext context) {
    final release = control.newer!;
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.primaryContainer,
      borderRadius: BorderRadius.circular(16),
      child: ListTile(
        leading: Icon(
          Icons.system_update_rounded,
          color: colors.onPrimaryContainer,
        ),
        title: Text(
          'CastSkip ${release.version} beschikbaar',
          style: TextStyle(color: colors.onPrimaryContainer),
        ),
        subtitle: Text(
          'Build ${release.build} · ${release.test ? "Test-APK" : "Release"} bekijken op GitHub',
          style: TextStyle(color: colors.onPrimaryContainer),
        ),
        trailing: const Icon(Icons.open_in_new, size: 18),
        onTap: () => control.openLink(release.tag),
      ),
    );
  }
}

class AboutCastSkip extends StatelessWidget {
  const AboutCastSkip(this.control, {super.key});
  final Control control;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'CastSkip ${control.version} · build ${control.build}',
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        title: const Text('Automatisch controleren'),
        subtitle: const Text(
          'Bij het openen, maximaal eens per 6 uur. GitHub ziet je IP-adres.',
        ),
        value: control.autoUpdates,
        onChanged: control.busy ? null : control.toggleUpdates,
      ),
      if (control.newer != null) UpdateBanner(control),
      if (control.checking)
        const LinearProgressIndicator()
      else if (control.updateMessage != null)
        Text(control.updateMessage!),
      OutlinedButton.icon(
        onPressed: control.checking ? null : control.checkUpdates,
        icon: const Icon(Icons.refresh_rounded),
        label: const Text('Controleer op updates'),
      ),
      for (final (label, key) in [
        ('GitHub-repository', 'repo'),
        ('Alle releases en APK’s', 'releases'),
      ])
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          trailing: const Icon(Icons.open_in_new, size: 18),
          onTap: () => control.openLink(key),
        ),
      const SizedBox(height: 12),
      const Center(child: Text('Gemaakt door')),
      TextButton.icon(
        onPressed: () => control.openLink('linkedin'),
        icon: const Icon(Icons.open_in_new, size: 18),
        label: const Text('Stijn van der Made · LinkedIn'),
      ),
    ],
  );
}
