import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:fl_clash/core/api/frame_channel.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/ohos/host.dart';
import 'package:fl_clash/ohos/session.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_test/flutter_test.dart';

class TestCore implements FrameChannel {
  final output = StreamController<Uint8List>.broadcast();
  final calls = <String>[];
  int? lastEngineStateSub;
  @override
  Stream<Uint8List> get frames => output.stream;
  @override
  Stream<ChannelEvent> get events => const Stream.empty();
  @override
  int get generation => 1;
  @override
  Future<int> waitUntilConnected(Duration timeout) async => 1;
  @override
  Future<void> close() => output.close();

  void pushEvent(int sub, List<Map<String, Object?>> data) {
    output.add(
      utf8.encode(
        jsonEncode({
          'jsonrpc': '2.0',
          'method': r'$/event',
          'params': {'sub': sub, 'data': data},
        }),
      ),
    );
  }

  @override
  void send(List<int> frame) {
    final rpc = jsonDecode(utf8.decode(frame));
    final String method = rpc['method'];
    calls.add(method);
    if (method == 'engine.state') lastEngineStateSub = calls.length;
    if (rpc['id'] == null) return;
    final result = switch (method) {
      'core.hello' => {
        'protocol': 1,
        'server': {'implementation': 'test', 'version': '1', 'build': 'test'},
        'platform': {'os': 'ohos', 'privileged': false, 'capabilities': []},
        'limits': {'maxMessage': 1000000, 'maxBatchBytes': 100000},
        'methods': ['config.apply'],
        'features': {},
        'engine': {'state': 'created'},
      },
      'proxy.watch' => {
        'sub': calls.length,
        'snapshot': {'groups': [], 'order': [], 'nodes': []},
      },
      'usage.take' => {'id': 0, 'entries': []},
      'config.validate' => {'issues': []},
      'config.apply' => {'warnings': []},
      'engine.state' => {
        'sub': calls.length,
        'snapshot': {'state': 'running'},
      },
      _ => {'sub': calls.length},
    };
    output.add(
      utf8.encode(
        jsonEncode({'jsonrpc': '2.0', 'id': rpc['id'], 'result': result}),
      ),
    );
  }
}

Future<void> waitFor(bool Function() condition, {Duration? timeout}) async {
  final deadline = DateTime.now().add(timeout ?? const Duration(seconds: 3));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('condition was not met in time');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'production session persists its profile and starts only on request',
    () async {
      final home = await Directory.systemTemp.createTemp('flclash-session');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(platform, (call) async {
            expect(call.method, 'home');
            return home.path;
          });
      final core = TestCore();
      final session = await HarmonySession.boot(
        open: (path) => HarmonyBackend.fromChannel(path, core),
      );
      addTearDown(() async {
        session.debounce?.cancel();
        session.clock?.cancel();
        session.container.dispose();
        await session.backend.close();
        await database.close();
        await home.delete(recursive: true);
      });
      final read = session.container.read;
      expect(read(currentProfileProvider)?.label, '本地直连');
      expect(
        core.calls,
        containsAllInOrder(['core.hello', 'core.init', 'config.apply']),
      );
      expect(core.calls, isNot(contains('engine.start')));
      final applied =
          jsonDecode(await File('${home.path}/active.yaml').readAsString())
              as Map<String, dynamic>;
      expect(applied['mixed-port'], 7890);
      expect(applied['port'], 0);
      expect(applied['profile'], {'store-selected': false});
      expect(applied['skip-auth-prefixes'], isEmpty);
      expect(applied['interface-name'], '');
      expect(applied['routing-mark'], 0);
      expect(applied['dns']['enable'], isTrue);
      expect(applied['dns']['enhanced-mode'], 'fake-ip');
      expect(applied['dns']['listen'], isNull);
      expect(applied['geox-url'], isA<Map>());
      expect(applied['geox-url']['mmdb'], contains('geoip.metadb'));
      expect(applied['global-ua'], startsWith('FlClash/v0.9.7'));
      expect(applied['find-process-mode'], isNotNull);
      expect(applied['geo-update-interval'], isA<int>());
      read(
        vpnSettingProvider.notifier,
      ).update((s) => s.copyWith(enable: false));
      final setup = read(setupActionProvider.notifier);
      await setup.setRunning(true);
      expect(read(isStartProvider), isTrue);
      await waitFor(() => core.calls.where((m) => m == 'engine.state').length >= 2);
      expect(core.lastEngineStateSub, isNotNull);
      // The Core reports a fatal engine fault while the UI believes it is running.
      core.pushEvent(core.lastEngineStateSub!, [
        {'state': 'failed', 'kind': 'core stopped'},
      ]);
      await waitFor(() => !read(isStartProvider));
      expect(core.calls, contains('engine.stop'));
      expect(read(runTimeProvider), isNull);
      // A later manual start still works and can be stopped again.
      await setup.setRunning(true);
      expect(read(isStartProvider), isTrue);
      await setup.setRunning(false);
      expect(read(isStartProvider), isFalse);
      expect(
        core.calls,
        containsAllInOrder(['engine.start', 'engine.state', 'engine.stop']),
      );
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final saved = jsonDecode(
        await File('${home.path}/settings.json').readAsString(),
      );
      expect(saved['currentProfileId'], read(currentProfileProvider)?.id);
      expect((await database.profilesDao.query().get()).single.label, '本地直连');
    },
  );
}