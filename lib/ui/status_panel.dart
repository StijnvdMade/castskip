import 'package:material_ui/material_ui.dart';

import '../monitor/model.dart';
import '../platform/control.dart';

const mint = Color(0xff70efd1);
const ink = Color(0xff102f39);

class StatusPanel extends StatelessWidget {
  const StatusPanel(this.control, {super.key});
  final Control control;

  @override
  Widget build(BuildContext context) {
    final state = control.state;
    final phase = state.phase;
    final color = switch (phase) {
      Phase.error => const Color(0xffffb7a3),
      Phase.retrying || Phase.waiting => const Color(0xffffd18a),
      Phase.idle => const Color(0xffc7d7de),
      _ => mint,
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff102b3c), Color(0xff154850)],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(21),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (phase.busy)
                  SizedBox.square(
                    dimension: 14,
                    child: CircularProgressIndicator(
                      color: color,
                      strokeWidth: 2,
                    ),
                  )
                else
                  Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    control.settings.sponsorOnly
                        ? 'SPONSORBLOCK'
                        : control.settings.diagnosis
                        ? 'DIAGNOSE'
                        : 'MONITOR',
                    style: TextStyle(
                      color: color,
                      fontSize: 12,
                      letterSpacing: 1.75,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (MediaQuery.textScalerOf(context).scale(14) < 21)
                  const SizedBox(
                    width: 88,
                    height: 26,
                    child: CustomPaint(painter: _Signal()),
                  ),
              ],
            ),
            const SizedBox(height: 9),
            Semantics(
              liveRegion: true,
              child: Text(
                phase.label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 27,
                  fontWeight: FontWeight.w700,
                  height: 1.14,
                  letterSpacing: -.65,
                ),
              ),
            ),
            const SizedBox(height: 7),
            Text(
              state.detail,
              style: const TextStyle(
                color: Color(0xffd0e0e5),
                fontSize: 15,
                height: 1.38,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 51),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                ),
                backgroundColor: state.running ? const Color(0xffe6f4f4) : mint,
                foregroundColor: ink,
                textStyle: const TextStyle(
                  fontFamily: "Roboto",
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
              onPressed: control.busy
                  ? null
                  : (state.running ? control.stop : control.start),
              icon: Icon(
                state.running ? Icons.stop_rounded : Icons.play_arrow_rounded,
                size: 25,
              ),
              label: Text(state.running ? 'Stop monitor' : 'Start monitor'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Signal extends CustomPainter {
  const _Signal();
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..strokeWidth = 3.4
      ..strokeCap = StrokeCap.round;
    const heights = [2, 4, 6, 9, 5, 3, 7, 11, 8, 4, 6, 3, 2];
    for (var i = 0; i < heights.length; i++) {
      pen.color = Color.lerp(const Color(0xff35606c), mint, i / 12)!;
      final x = 2 + i * 7.0;
      final h = heights[i].toDouble();
      canvas.drawLine(Offset(x, 13 - h), Offset(x, 13 + h), pen);
    }
  }

  @override
  bool shouldRepaint(_Signal oldDelegate) => false;
}
