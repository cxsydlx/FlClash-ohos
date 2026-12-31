import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'ohos/app.dart';
import 'demo/session.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const DemoRoot());
}

class DemoRoot extends StatefulWidget {
  const DemoRoot({super.key});
  @override
  State<DemoRoot> createState() => _DemoRootState();
}

class _DemoRootState extends State<DemoRoot> {
  final session = DemoSession();

  @override
  Widget build(BuildContext context) => UncontrolledProviderScope(
    container: session.container,
    child: const FlClashApp(),
  );

  @override
  void dispose() {
    session.dispose();
    super.dispose();
  }
}
