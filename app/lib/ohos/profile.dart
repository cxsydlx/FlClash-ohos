import 'dart:convert';
import 'package:yaml/yaml.dart';
import 'package:fl_clash/common/recipe.dart' show defaultDnsSection;
import 'package:fl_clash/core/api/dto.dart' show ProfilePreview, OutboundRef;

ProfilePreview sourcePreviewOf(String source, {required bool document}) {
  final data = loadYaml(source) as Map;
  List<OutboundRef> refs(String key) => [
    for (final entry in data[key] as List? ?? [])
      if (entry is Map && entry['name'] is String && entry['type'] is String)
        OutboundRef(name: entry['name'], type: entry['type']),
  ];
  final rules = data['rules'] as List? ?? [];
  return ProfilePreview(
    proxies: refs('proxies'),
    proxyGroups: refs('proxy-groups'),
    rules: rules.length,
    matchRules: rules
        .whereType<String>()
        .where((r) => r.startsWith('MATCH,'))
        .toList(),
    document: document ? source : null,
  );
}

const directProfile = '''
mode: rule
proxy-groups:
  - name: 本地策略
    type: select
    proxies: [DIRECT, REJECT]
rules:
  - MATCH,本地策略
''';

Map<String, dynamic> _mapOf(Object? value) => value is Map
    ? Map<String, dynamic>.from(value)
    : <String, dynamic>{};

/// Same as the recipe's nested override entries: picked map fields replace only
/// their own field (`sniffer.sniff`, `dns.fallback-filter`), everything else is
/// replaced whole.
Map<String, dynamic> _merge(Map<String, dynamic> base, Map<dynamic, dynamic> patch) {
  final result = Map<String, dynamic>.from(base);
  for (final entry in patch.entries) {
    final key = entry.key as String;
    final current = result[key];
    final value = entry.value;
    if (current is Map && value is Map) {
      result[key] = _merge(_mapOf(current), value);
    } else if (value is Map) {
      result[key] = _mapOf(value);
    } else {
      result[key] = value;
    }
  }
  return result;
}

/// Materialises [source] the way the recipe builds a profile for the Core:
/// the profile's own values, the picked overrides, and what the app fixes for
/// the device (listeners, DNS, store-selected and the outbound interface).
// Imported subscriptions supply routes, never device listeners or the API.
Map<String, dynamic> prepareProfile(
  String source, {
  required int port,
  required String mode,
  required bool lan,
  required List<String> credentials,
  Map<String, Object?> overrides = const {},
  List<String> addedRules = const [],
  bool appendSystemDns = false,
}) {
  final decoded = loadYaml(source);
  if (decoded is! Map) throw const FormatException('配置应为 YAML 对象');
  final data = jsonDecode(jsonEncode(decoded)) as Map<String, dynamic>;
  final dnsOverride = overrides['dns'];
  for (final entry in overrides.entries) {
    if (entry.key == 'dns') continue;
    final current = data[entry.key];
    final value = entry.value;
    if (current is Map && value is Map) {
      data[entry.key] = _merge(_mapOf(current), value);
    } else if (value is Map) {
      data[entry.key] = _mapOf(value);
    } else {
      data[entry.key] = value;
    }
  }
  if (addedRules.isNotEmpty) {
    data['rules'] = [...addedRules, ...?data['rules'] as List?];
  }
  for (final key in data.keys.toList()) {
    if (key.startsWith('external-') ||
        const {
          'tun',
          'listeners',
          'port',
          'socks-port',
          'redir-port',
          'tproxy-port',
          'ss-config',
          'vmess-config',
          'secret',
          'skip-auth-prefixes',
          'lan-allowed-ips',
          'lan-disallowed-ips',
          'interface-name',
          'routing-mark',
          'iptables',
          'tunnels',
          'mesh',
          'mitm',
          'tailscale',
        }.contains(key)) {
      data.remove(key);
    }
  }
  data.addAll({
    'mixed-port': port,
    'port': 0,
    'socks-port': 0,
    'redir-port': 0,
    'tproxy-port': 0,
    'mode': mode,
    'allow-lan': lan,
    'bind-address': lan ? '*' : '127.0.0.1',
    'authentication': credentials,
    'skip-auth-prefixes': const <String>[],
    'interface-name': '',
    'routing-mark': 0,
    'profile': {..._mapOf(data['profile']), 'store-selected': false},
  });
  // A profile whose own DNS is off runs the app's default resolver section;
  // picked DNS overrides land on top of it, field by field.
  final sourceDns = _mapOf(data['dns']);
  final dns = sourceDns['enable'] == true
      ? Map<String, dynamic>.from(sourceDns)
      : Map<String, dynamic>.from(defaultDnsSection);
  if (dnsOverride is Map) {
    final merged = _merge(dns, dnsOverride);
    dns
      ..clear()
      ..addAll(merged);
  }
  dns.remove('listen');
  if (appendSystemDns) {
    final servers = List<dynamic>.from(dns['nameserver'] as List? ?? const []);
    if (!servers.contains('system://')) {
      servers.add('system://');
      dns['nameserver'] = servers;
    }
  }
  data['dns'] = dns;
  return data;
}