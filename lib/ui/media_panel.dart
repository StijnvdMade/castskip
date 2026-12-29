import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../monitor/model.dart';
import '../platform/control.dart';

class MediaPanel extends StatefulWidget {
  const MediaPanel(this.control, this.media, {super.key});
  final Control control;
  final MediaStatus media;
  @override
  State<MediaPanel> createState() => _MediaPanelState();
}

class _MediaPanelState extends State<MediaPanel> {
  final _clock = Stopwatch()..start();
  Timer? _timer;
  double? _seek, _volume;

  @override
  void initState() {
    super.initState();
    _syncClock();
  }

  @override
  void didUpdateWidget(MediaPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.media != oldWidget.media) _syncClock();
  }

  void _syncClock() {
    _timer?.cancel();
    _clock.reset();
    if (widget.media.playing == true && widget.media.canSeek) {
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (_clock.elapsed.inSeconds >= 30) timer.cancel();
        setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _time(double seconds) {
    final t = seconds.floor();
    final h = t ~/ 3600;
    final m = t ~/ 60 % 60;
    final s = (t % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.media;
    final on = !widget.control.busy && !widget.control.settings.diagnosis;
    final ready = on && !m.ad && m.hasVideo;
    final seekable = ready && m.canSeek && _clock.elapsed.inSeconds < 30;
    final length = max(0.0, (m.duration ?? 0) - .01);
    final progress =
        (m.seconds ?? 0) +
        (m.playing == true ? _clock.elapsedMilliseconds / 1000 * m.speed : 0);
    final current = (_seek ?? progress).clamp(0.0, length);
    final volume = m.volume;
    void send(MediaKey key, [Object? value]) =>
        unawaited(widget.control.media(m.revision, key, value));
    void jump(int delta) =>
        send(MediaKey.seek, (current + delta).clamp(0.0, length));

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (m.title != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Tooltip(
                message: m.title!,
                child: Text(
                  m.title!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 17,
                  ),
                ),
              ),
            ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                m.title == null
                    ? 'Mediabediening'
                    : m.ad
                    ? 'Reclame'
                    : m.playing == null
                    ? 'Laden'
                    : m.playing!
                    ? 'Speelt af'
                    : 'Gepauzeerd',
                style: m.title == null
                    ? const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)
                    : Theme.of(context).textTheme.bodySmall,
              ),
              if (m.canSeek)
                Text(
                  '${_time(current)} / ${_time(m.duration!)}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
          if (m.ad || !m.canSeek)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                m.ad
                    ? 'Reclame actief · video tijdelijk geblokkeerd'
                    : m.hasVideo
                    ? 'Zoeken is nu niet beschikbaar.'
                    : 'Wachten op de afspeelstatus…',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            )
          else
            Semantics(
              label: 'Afspeelpositie',
              child: Slider(
                value: current,
                max: max(length, .01),
                semanticFormatterCallback: _time,
                onChanged: seekable ? (v) => setState(() => _seek = v) : null,
                onChangeEnd: (v) {
                  setState(() => _seek = null);
                  if (seekable) send(MediaKey.seek, v);
                },
              ),
            ),
          if (!m.ad)
            Wrap(
              alignment: WrapAlignment.spaceEvenly,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Vorige video',
                  onPressed: ready ? () => send(MediaKey.previous) : null,
                  icon: const Icon(Icons.skip_previous_rounded),
                ),
                IconButton(
                  tooltip: '10 seconden terug',
                  onPressed: seekable ? () => jump(-10) : null,
                  icon: const Icon(Icons.replay_10_rounded),
                ),
                IconButton.filled(
                  tooltip: m.playing == true ? 'Pauzeren' : 'Afspelen',
                  iconSize: 30,
                  icon: Icon(
                    m.playing == true
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                  ),
                  onPressed: ready && m.playing != null
                      ? () => send(m.playing! ? MediaKey.pause : MediaKey.play)
                      : null,
                ),
                IconButton(
                  tooltip: '10 seconden vooruit',
                  onPressed: seekable ? () => jump(10) : null,
                  icon: const Icon(Icons.forward_10_rounded),
                ),
                IconButton(
                  tooltip: 'Volgende video',
                  onPressed: ready ? () => send(MediaKey.next) : null,
                  icon: const Icon(Icons.skip_next_rounded),
                ),
              ],
            ),
          const Divider(height: 16),
          if (volume == null)
            const Text('Geen regelbaar Cast-volume gemeld.')
          else
            Row(
              children: [
                IconButton(
                  tooltip: volume.muted ? 'Geluid aan' : 'Dempen',
                  onPressed: on
                      ? () => send(MediaKey.mute, !volume.muted)
                      : null,
                  icon: Icon(
                    volume.muted
                        ? Icons.volume_off_rounded
                        : Icons.volume_up_rounded,
                  ),
                ),
                Expanded(
                  child: Semantics(
                    label: 'Chromecast-volume',
                    child: Slider(
                      value: _volume ?? volume.level,
                      semanticFormatterCallback: (v) => '${(100 * v).round()}%',
                      onChanged: on ? (v) => setState(() => _volume = v) : null,
                      onChangeEnd: (v) {
                        setState(() => _volume = null);
                        if (on) send(MediaKey.volume, v);
                      },
                    ),
                  ),
                ),
                Text('${(100 * (_volume ?? volume.level)).round()}%'),
              ],
            ),
        ],
      ),
    );
  }
}
