import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../monitor/model.dart';
import '../platform/control.dart';
import 'discovery.dart';
import 'media_panel.dart';
import 'playback_options.dart';
import 'sheets.dart';
import 'status_panel.dart';
import 'updates.dart';

class CastSkipApp extends StatefulWidget {
  const CastSkipApp({super.key, required this.control});
  final Control control;
  @override
  State<CastSkipApp> createState() => _CastSkipAppState();
}

class _CastSkipAppState extends State<CastSkipApp> {
  late final AppLifecycleListener listener;
  @override
  void initState() {
    super.initState();
    widget.control.restore();
    listener = AppLifecycleListener(onResume: widget.control.restore);
  }

  @override
  void dispose() {
    listener.dispose();
    widget.control.dispose();
    super.dispose();
  }

  ThemeData _theme(Brightness mode) {
    final dark = mode == Brightness.dark;
    final colors =
        ColorScheme.fromSeed(
          seedColor: const Color(0xff007661),
          brightness: mode,
        ).copyWith(
          primary: dark ? mint : const Color(0xff006857),
          surface: dark ? const Color(0xff19282d) : Colors.white,
          onSurface: dark ? const Color(0xffeaf4f5) : const Color(0xff142e37),
          onSurfaceVariant: dark
              ? const Color(0xffb0c7ca)
              : const Color(0xff50646a),
          outlineVariant: dark
              ? const Color(0xff33454a)
              : const Color(0xffdce6e6),
        );
    return ThemeData(
      colorScheme: colors,
      scaffoldBackgroundColor: dark
          ? const Color(0xff0e191d)
          : const Color(0xfff3f7f7),
      dividerColor: colors.outlineVariant,
      listTileTheme: ListTileThemeData(
        titleTextStyle: TextStyle(
          fontFamily: "Roboto",
          color: colors.onSurface,
          fontWeight: FontWeight.w600,
          fontSize: 16,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.control,
    builder: (context, _) => MaterialApp(
      title: 'CastSkip',
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      themeMode: switch (widget.control.settings.theme) {
        Appearance.light => ThemeMode.light,
        Appearance.dark => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      home: _Home(widget.control),
    ),
  );
}

class _Home extends StatelessWidget {
  const _Home(this.control);
  final Control control;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final settings = control.settings;
    final state = control.state;
    final enabled = !control.busy;
    final connection = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StatusPanel(control),
        if (state.media case final media? when settings.fullControls) ...[
          const SizedBox(height: 14),
          _Surface(
            child: MediaPanel(control, media, key: ValueKey(media.revision)),
          ),
        ],
        const SizedBox(height: 14),
        _Surface(
          child: Column(
            children: [
              ListTile(
                onTap: enabled ? () => editIp(context, control) : null,
                minVerticalPadding: 12,
                leading: _IconBadge(Icons.cast_rounded),
                title: const Text('Chromecast'),
                subtitle: Text(
                  settings.ip,
                  style: const TextStyle(
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                trailing: const Icon(
                  Icons.edit_outlined,
                  size: 21,
                  semanticLabel: 'IP-adres wijzigen',
                ),
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              TextButton.icon(
                onPressed: enabled
                    ? () => chooseChromecast(context, control)
                    : null,
                icon: const Icon(Icons.search_rounded),
                label: const Text('Chromecast zoeken'),
              ),
            ],
          ),
        ),
      ],
    );
    final actions = settings.sponsorOnly
        ? _SponsorPanel(control)
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Surface(
                child: Column(
                  children: [
                    SwitchListTile.adaptive(
                      title: const Text('Automatisch overslaan'),
                      subtitle: Text(
                        settings.diagnosis
                            ? 'Uit tijdens diagnose'
                            : 'Alleen bij een skipsignaal',
                      ),
                      value: settings.automatic && !settings.diagnosis,
                      onChanged: !enabled || settings.diagnosis
                          ? null
                          : (v) =>
                                control.save(settings.copyWith(automatic: v)),
                    ),
                    const Divider(height: 1, indent: 16, endIndent: 16),
                    SwitchListTile.adaptive(
                      title: const Text('Diagnosemodus'),
                      subtitle: const Text('Alleen kijken en loggen'),
                      value: settings.diagnosis,
                      onChanged: !enabled
                          ? null
                          : (v) => control.save(
                              settings.copyWith(diagnosis: v, automatic: false),
                            ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed:
                              enabled &&
                                  !settings.diagnosis &&
                                  state.offer != null
                              ? control.skip
                              : null,
                          icon: const Icon(Icons.skip_next_rounded),
                          label: const Text('Skipknop gebruiken'),
                        ),
                      ),
                    ),
                    if (state.media case final media?
                        when settings.fullControls)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 48),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Video herladen'),
                              onPressed:
                                  !enabled ||
                                      state.offer != null ||
                                      !media.hasVideo ||
                                      media.reloadIssue != null ||
                                      state.phase == Phase.sending
                                  ? null
                                  : () => control.media(
                                      media.revision,
                                      MediaKey.reload,
                                    ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              state.offer != null
                                  ? 'Gebruik de beschikbare skipknop.'
                                  : media.reloadIssue ??
                                        (!media.hasVideo
                                            ? 'Geen betrouwbare videopositie.'
                                            : 'Herlaadt vanaf de onthouden positie. YouTube kan de wachtrij wijzigen.'),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              _Surface(
                child: ListTile(
                  leading: const Icon(Icons.tune_rounded),
                  onTap: () => showPreferences(context, control),
                  title: const Text('Afspeelopties'),
                  subtitle: Text(
                    settings.diagnosis
                        ? 'Gepauzeerd voor diagnose'
                        : !settings.needsPlayback
                        ? 'Herladen, Autoplay en SponsorBlock'
                        : [
                            if (settings.reloadEnabled)
                              'Herladen na ${settings.delay} s (max. ${settings.attempts}×/min)',
                            if (settings.autoplayEnabled) 'Autoplay',
                            if (settings.segmentsEnabled) 'SponsorBlock',
                          ].join(' · '),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                ),
              ),
              const SizedBox(height: 10),
              _Surface(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 17,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      _IconBadge(Icons.send_outlined),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Verzonden verzoeken',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 3),
                            if (state.seeks + state.reloads > 0)
                              Text(
                                'Skip ${state.sent - state.reloads - state.seeks} · Herladen ${state.reloads} · Segmenten ${state.seeks}',
                                style: const TextStyle(fontSize: 13),
                              ),
                            const Text(
                              'Tv-bevestiging onbekend',
                              style: TextStyle(fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${state.sent}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 24,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
    return Scaffold(
      body: SafeArea(
        child: control.loading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 920),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 10, 18, 26),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.cast_connected_rounded,
                                color: colors.primary,
                                size: 29,
                              ),
                              const SizedBox(width: 10),
                              const Expanded(
                                child: Text(
                                  'CastSkip',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 25,
                                    letterSpacing: -.9,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Instellingen',
                                onPressed: () =>
                                    showPreferences(context, control),
                                icon: const Icon(Icons.tune_rounded),
                              ),
                            ],
                          ),
                          const SizedBox(height: 13),
                          if (control.newer != null) ...[
                            UpdateBanner(control),
                            const SizedBox(height: 12),
                          ],
                          if (control.error != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Material(
                                color: colors.errorContainer,
                                borderRadius: BorderRadius.circular(16),
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        control.error!,
                                        style: TextStyle(
                                          color: colors.onErrorContainer,
                                        ),
                                      ),
                                      if (control.needsPermission)
                                        TextButton(
                                          onPressed: control.openSettings,
                                          child: const Text(
                                            'Open instellingen',
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          LayoutBuilder(
                            builder: (context, bounds) => bounds.maxWidth >= 680
                                ? Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(child: connection),
                                      const SizedBox(width: 16),
                                      Expanded(child: actions),
                                    ],
                                  )
                                : Column(
                                    children: [
                                      connection,
                                      const SizedBox(height: 14),
                                      actions,
                                    ],
                                  ),
                          ),
                          if (!settings.sponsorOnly) ...[
                            const SizedBox(height: 19),
                            _Activity(state),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

class _IconBadge extends StatelessWidget {
  const _IconBadge(this.icon);
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: c.primary.withValues(alpha: .09),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Icon(icon, color: c.primary, size: 22),
    );
  }
}

class _Surface extends StatelessWidget {
  const _Surface({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Material(
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: child,
  );
}

class _Activity extends StatelessWidget {
  const _Activity(this.state);
  final Snapshot state;
  Future<void> _copy(BuildContext context) async {
    var message = 'Logboek gekopieerd.';
    try {
      await Clipboard.setData(ClipboardData(text: state.log.join('\n')));
    } catch (_) {
      message = 'Kopiëren is mislukt.';
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          const Expanded(
            child: Text(
              'Logboek',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          IconButton(
            tooltip: 'Logboek kopiëren',
            onPressed: state.log.isEmpty ? null : () => _copy(context),
            icon: const Icon(Icons.content_copy_rounded, size: 20),
          ),
        ],
      ),
      if (state.log.isEmpty)
        Text(
          'Hier verschijnen de laatste 40 meldingen.',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        )
      else
        for (final entry in state.log)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              entry,
              style: const TextStyle(
                fontSize: 13,
                height: 1.45,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
    ],
  );
}

class _SponsorPanel extends StatelessWidget {
  const _SponsorPanel(this.control);
  final Control control;
  @override
  Widget build(BuildContext context) {
    final state = control.state;
    return _Surface(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Alleen SponsorBlock',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  onPressed: () => showPreferences(context, control),
                  tooltip: 'Modus wijzigen',
                  icon: const Icon(Icons.tune_rounded),
                ),
              ],
            ),
            if (state.media?.title case final title?) ...[
              Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 12),
            ],
            const Text('Automatisch overslaan in de video'),
            const SizedBox(height: 8),
            CategoryChips(control),
            const Divider(height: 26),
            Text('Verzonden segmentverzoeken · ${state.seeks}'),
            const SizedBox(height: 6),
            Text(
              'SponsorBlock · sponsor.ajay.app · CC BY-NC-SA 4.0',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
