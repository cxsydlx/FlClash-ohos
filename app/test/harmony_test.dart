import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:fl_clash/ohos/profile.dart';
import 'package:fl_clash/ohos/extension_channel.dart';
import 'package:fl_clash/common/common.dart' show StringExtension;
import 'package:fl_clash/common/recipe.dart' show defaultDnsSection;
import 'package:fl_clash/core/desktop/ipc_auth.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/clash_config.dart';

List<int> packet(List<int> bytes) => [
  ...(ByteData(
    4,
  )..setUint32(0, bytes.length, Endian.little)).buffer.asUint8List(),
  ...bytes,
];

void main() {
  test('profile preview and rule priority follow the imported source', () {
    final preview = sourcePreviewOf(directProfile, document: true);
    expect(preview.proxyGroups.single.name, '本地策略');
    expect(preview.document, directProfile);
    final profile = prepareProfile(
      directProfile,
      port: 7890,
      mode: 'global',
      lan: false,
      credentials: [],
      addedRules: ['DOMAIN,example.org,REJECT'],
      overrides: {
        'dns': {
          'enable': true,
          'nameserver': ['192.0.2.1'],
        },
      },
    );
    expect(profile['rules'], ['DOMAIN,example.org,REJECT', 'MATCH,本地策略']);
    expect(profile['dns']['nameserver'], ['192.0.2.1']);
    expect(profile['dns']['enable'], isTrue);
    expect(profile['mixed-port'], 7890);
    expect(profile['port'], 0);
    expect(profile['socks-port'], 0);
    expect(profile['redir-port'], 0);
    expect(profile['tproxy-port'], 0);
    expect(profile['mode'], 'global');
    expect(profile['profile'], {'store-selected': false});
    expect(profile['skip-auth-prefixes'], isEmpty);
    expect(profile['interface-name'], '');
    expect(profile['routing-mark'], 0);
  });
  test('remote YAML cannot enable listeners or override device settings', () {
    final data = prepareProfile(
      '''$directProfile
mixed-port: 8888
allow-lan: true
external-controller: 0.0.0.0:9999
listeners: [{port: 9000}]
tun: {enable: true}
dns: {listen: "0.0.0.0:53"}
''',
      port: 7890,
      mode: 'rule',
      lan: false,
      credentials: [],
    );
    expect(data['allow-lan'], isFalse);
    expect(data['mixed-port'], 7890);
    expect(data['dns']['listen'], isNull);
    expect(data['dns']['enable'], isTrue);
    expect(data['dns']['enhanced-mode'], 'fake-ip');
    expect(data['rules'], ['MATCH,本地策略']);
    for (final key in ['external-controller', 'listeners', 'tun']) {
      expect(data.containsKey(key), isFalse);
    }
  });
  test('dns and sniffer overrides merge nested fields', () {
    final data = prepareProfile(
      '''
dns:
  enable: true
  nameserver: [192.0.2.53]
  fallback-filter:
    geoip: false
    domain: [example.com]
sniffer:
  enable: true
  sniff:
    HTTP: {ports: [80]}
    TLS: {ports: [443]}
''',
      port: 7890,
      mode: 'rule',
      lan: false,
      credentials: [],
      overrides: {
        'dns': {
          'fallback-filter': {'geoip': true},
        },
        'sniffer': {
          'sniff': {
            'QUIC': {'ports': [443]},
          },
        },
      },
    );
    expect(data['dns']['nameserver'], ['192.0.2.53']);
    expect(data['dns']['fallback-filter'], {
      'geoip': true,
      'domain': ['example.com'],
    });
    expect(data['sniffer']['sniff'], {
      'HTTP': {'ports': [80]},
      'TLS': {'ports': [443]},
      'QUIC': {'ports': [443]},
    });
    expect(data['sniffer']['enable'], isTrue);
  });
  test('dns overrides apply on the default section and can append system dns', () {
    final off = prepareProfile(
      directProfile,
      port: 7890,
      mode: 'rule',
      lan: false,
      credentials: [],
      appendSystemDns: true,
      overrides: {
        'dns': {
          'nameserver': ['192.0.2.53'],
        },
      },
    );
    expect(off['dns']['enable'], isTrue);
    expect(off['dns']['enhanced-mode'], 'fake-ip');
    expect(off['dns']['nameserver'], ['192.0.2.53', 'system://']);
    final once = prepareProfile(
      directProfile,
      port: 7890,
      mode: 'rule',
      lan: false,
      credentials: [],
      appendSystemDns: true,
    );
    expect(once['dns']['nameserver'], [
      ...(defaultDnsSection['nameserver']! as List),
    ]);
    final own = prepareProfile(
      '''
dns:
  enable: true
  nameserver: [192.0.2.53]
''',
      port: 7890,
      mode: 'rule',
      lan: false,
      credentials: [],
      appendSystemDns: true,
    );
    expect(own['dns']['nameserver'], ['192.0.2.53', 'system://']);
  });
  test('picked general, host and ua overrides reach the config', () {
    const patch = PatchClashConfig(
      globalUa: 'FlClash-Test/1',
      hosts: {'example.org': '192.0.2.1'},
      findProcessMode: FindProcessMode.always,
      geoAutoUpdate: false,
      geoUpdateInterval: 12,
      generalOverrideKeys: {GeneralOverrideKey.ipv6},
      ipv6: true,
    );
    final data = prepareProfile(
      directProfile,
      port: 7890,
      mode: 'rule',
      lan: false,
      credentials: [],
      overrides: {
        ...patch.generalOverrideJson,
        'geox-url': patch.geoXUrl.raw,
        'global-ua': patch.globalUa,
        'find-process-mode': patch.findProcessMode.name,
        'geo-auto-update': patch.geoAutoUpdate,
        'geo-update-interval': patch.geoUpdateInterval,
        'hosts': {
          for (final entry in patch.hosts.entries)
            entry.key: entry.value.splitByMultipleSeparators,
        },
      },
    );
    expect(data['ipv6'], isTrue);
    expect(data['unified-delay'], isNull);
    expect(data['tcp-concurrent'], isNull);
    expect(data['global-ua'], 'FlClash-Test/1');
    expect(data['hosts'], {'example.org': '192.0.2.1'});
    expect(data['find-process-mode'], 'always');
    expect(data['geo-auto-update'], isFalse);
    expect(data['geo-update-interval'], 12);
    expect(data['geox-url'], patch.geoXUrl.raw);
  });
  for (final valid in [true, false]) {
    test('extension handshake with fragmented frames valid=$valid', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final pending = server.first;
      final socket = await Socket.connect(server.address, server.port);
      final peer = await pending;
      addTearDown(() async {
        peer.destroy();
        socket.destroy();
        await server.close();
      });
      const token = '0123456789abcdef0123456789abcdef';
      final auth = IpcHandshake(valid ? token : '0' * 32);
      final received = <int>[];
      var responded = false;
      peer.listen((bytes) {
        received.addAll(bytes);
        if (!responded && received.length >= 20) {
          responded = true;
          final response = packet(auth.receive(received.sublist(4, 20))!);
          peer.add(response.sublist(0, 2));
          Future<void>.delayed(
            const Duration(milliseconds: 5),
            () => peer.add(response.sublist(2)),
          );
        } else if (valid && received.length >= 56 && !auth.isComplete) {
          auth.receive(received.sublist(24, 56));
          peer.add([
            ...packet([1, 2]),
            ...packet([3]),
          ]);
        }
      });
      final result = ExtensionChannel.fromSocket(socket, token);
      if (!valid) {
        await expectLater(result, throwsFormatException);
        return;
      }
      final channel = await result;
      expect(
        await channel.frames
            .take(2)
            .toList()
            .timeout(const Duration(seconds: 3)),
        [
          [1, 2],
          [3],
        ],
      );
      expect(auth.isComplete, isTrue);
      await channel.close();
    });
  }
}