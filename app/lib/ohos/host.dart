import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:fl_clash/core/api/channels/ffi_channel.dart';
import 'package:fl_clash/core/api/core_client.dart';
import 'package:fl_clash/core/api/frame_channel.dart';
import 'package:fl_clash/core/api/rpc_core_api.dart';
import 'package:fl_clash/core/core.dart';
import 'package:flutter/services.dart';

import 'extension_channel.dart';

const platform = MethodChannel('flclash/ohos');

final class _Host extends Struct {
  external Pointer<Void> context;
  external Pointer<Void> protect;
  external Pointer<Void> release;
}

void _startLocal() {
  final so = DynamicLibrary.open('libconcord.so');
  final start = so.lookupFunction<Int32 Function(), int Function()>(
    'concord_start',
  );
  final register = so
      .lookupFunction<
        Int32 Function(Pointer<_Host>),
        int Function(Pointer<_Host>)
      >('concord_set_platform_host');
  if (start() != 0) throw StateError('Concord 启动失败');
  final host = calloc<_Host>();
  try {
    if (register(host) != 0) throw StateError('Concord 平台初始化失败');
  } finally {
    calloc.free(host);
  }
}

class Endpoint {
  final FrameChannel channel;
  late final client = CoreClient(channel, clientVersion: '0.9.7');
  late final api = RpcCoreApi(client);
  Endpoint(this.channel);

  Future<void> initialize(String home) async {
    final hello = await client.ready().timeout(const Duration(seconds: 8));
    if (hello.protocol != 1 || !hello.methods.contains('config.apply')) {
      throw StateError('不兼容的 Concord 协议 ${hello.protocol}');
    }
    if (hello.engine.state == EngineState.created) {
      await api.init(home: home).timeout(const Duration(seconds: 15));
    }
  }

  Future<void> close() async {
    await client.close();
    await channel.close();
  }
}

class HarmonyBackend extends CoreBackend {
  final String home;
  final Endpoint local;
  Endpoint? vpn;
  int _revision = 0;
  HarmonyBackend._(this.home, this.local);
  Endpoint get active => vpn ?? local;
  @override
  RpcCoreApi get api => active.api;
  @override
  int get lifecycleRevision => _revision;
  CoreLifecycleResult _applied() => CoreLifecycleResult(
    revision: ++_revision,
    outcome: CoreLifecycleOutcome.applied,
  );

  static Future<HarmonyBackend> open(String home) async {
    _startLocal();
    return fromChannel(home, FfiFrameChannel()..connect());
  }

  static Future<HarmonyBackend> fromChannel(
    String home,
    FrameChannel channel,
  ) async {
    final endpoint = Endpoint(channel);
    try {
      await endpoint.initialize(home);
      return HarmonyBackend._(home, endpoint);
    } catch (_) {
      await endpoint.close();
      rethrow;
    }
  }

  File get marker => File('$home/vpn.ready');
  Future<String> _token() async {
    final key = File('$home/vpn.key');
    if (!await key.exists()) {
      final value = randomBytes(
        16,
      ).map((v) => v.toRadixString(16).padLeft(2, '0')).join();
      await key.writeAsString(value, flush: true);
    }
    final token = await key.readAsString();
    if (!RegExp(r'^[a-f0-9]{32}$').hasMatch(token)) {
      throw StateError('VPN 会话凭据无效');
    }
    return token;
  }

  Future<void> connectExtension() async {
    if (vpn != null) return;
    final session = Endpoint(
      await ExtensionChannel.connect('$home/core.sock', await _token()),
    );
    try {
      final vpnHome = await Directory('$home/vpn').create(recursive: true);
      await session.initialize(vpnHome.path);
      vpn = session;
    } catch (_) {
      await session.close();
      rethrow;
    }
  }

  Future<int> requestTunnel() async {
    await _token();
    if (await marker.exists()) await marker.delete();
    try {
      await platform.invokeMethod<void>('start').timeout(
        const Duration(seconds: 8),
        onTimeout: () => throw TimeoutException('请求鸿蒙 VPN 授权超时'),
      );
      for (var attempt = 0; attempt < 150; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (!await marker.exists()) continue;
        final result = await marker.readAsString();
        final handle = int.tryParse(result);
        if (handle == null || handle <= 0) throw StateError(result);
        await connectExtension();
        return handle;
      }
      throw TimeoutException('等待鸿蒙 VPN 扩展超时');
    } catch (_) {
      await stopExtension();
      rethrow;
    }
  }

  Future<void> attachTunnel(int handle) => active.client.call<void>(
    'tun.start',
    params: {
      'source': {'kind': 'inherited', 'handle': handle},
      'mtu': 1500,
      'address': ['172.19.0.1/30'],
      'dns': ['172.19.0.2'],
    },
    decode: (_) {},
    timeout: const Duration(seconds: 10),
  );

  Future<void> stopExtension() async {
    final previous = vpn;
    vpn = null;
    try {
      await platform
          .invokeMethod<void>('stop')
          .timeout(const Duration(seconds: 3));
    } catch (_) {
      // The extension may already be gone (crashed or stopped by the system).
    } finally {
      try {
        if (await marker.exists()) await marker.delete();
      } catch (_) {}
      await previous?.close();
    }
  }

  @override
  Future<CoreLifecycleResult> start() async {
    await active.client.ready();
    return _applied();
  }

  @override
  Future<CoreLifecycleResult> restart() => start();
  @override
  Future<CoreLifecycleResult> close() async {
    await vpn?.close();
    await local.close();
    return _applied();
  }
}
