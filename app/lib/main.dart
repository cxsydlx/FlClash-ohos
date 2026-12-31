import 'dart:async';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'ohos/app.dart';
import 'ohos/session.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const HarmonyRoot());
}

class HarmonyRoot extends StatefulWidget {
  const HarmonyRoot({super.key});
  @override
  State<HarmonyRoot> createState() => _HarmonyRootState();
}

class _HarmonyRootState extends State<HarmonyRoot> {
  Timer? updates;
  late Future<HarmonySession> boot = initialize();

  Future<HarmonySession> initialize() async {
    final session = await HarmonySession.boot();
    void refresh() {
      unawaited(
        session
            .read(resourcesActionProvider.notifier)
            .autoUpdate()
            .catchError(session.log),
      );
    }

    if (mounted) {
      updates = Timer.periodic(const Duration(minutes: 5), (_) => refresh());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) refresh();
      });
    }
    return session;
  }

  @override
  void dispose() {
    updates?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<HarmonySession>(
    future: boot,
    builder: (_, snapshot) {
      if (snapshot.data case final session?) {
        return UncontrolledProviderScope(
          container: session.container,
          child: const FlClashApp(),
        );
      }
      return Directionality(
        textDirection: TextDirection.ltr,
        child: ColoredBox(
          color: const Color(0xff282323),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: GestureDetector(
                onTap: snapshot.hasError
                    ? () => setState(() {
                        boot = initialize();
                      })
                    : null,
                child: Text(
                  snapshot.hasError
                      ? 'Concord 初始化失败\n${snapshot.error}\n\n点击重试'
                      : '正在初始化 Concord…',
                  style: const TextStyle(
                    color: Color(0xffffeee8),
                    fontSize: 16,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
