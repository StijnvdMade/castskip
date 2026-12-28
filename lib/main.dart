import 'package:material_ui/material_ui.dart';

import 'platform/control.dart';
import 'ui/home.dart';

@pragma('vm:entry-point')
Future<void> monitorMain() => runWorker();

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(CastSkipApp(control: Control()));
}
