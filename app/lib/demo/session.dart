import 'dart:async';
import 'dart:math';

import 'package:fl_clash/common/app_ports.dart';
import 'package:fl_clash/common/constant.dart' show defaultPrimaryColor;
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/service_probe.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/ip_quality.dart';
import 'package:fl_clash/providers/outbound_ip.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/routed_probe.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/navigation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'collections.dart';
import 'data.dart';
import 'profiles.dart';
import 'usage.dart';
import 'package:prism_ui/prism_ui.dart' show ThemeMode;

const nodes = [
  Proxy(name: '香港 01', type: 'Shadowsocks'),
  Proxy(name: '香港 02', type: 'Trojan'),
  Proxy(name: '东京 01', type: 'VLESS'),
  Proxy(name: '新加坡 01', type: 'VMess'),
  Proxy(name: '首尔 01', type: 'Trojan'),
  Proxy(name: '洛杉矶 01', type: 'Shadowsocks'),
];

const groupName = '国外策略';

final demoExit = Provider<String>((ref) {
  final mode = ref.watch(patchClashConfigProvider.select((c) => c.mode));
  if (mode == Mode.direct || !ref.watch(isStartProvider)) return 'DIRECT';
  final group = mode == Mode.global ? 'GLOBAL' : groupName;
  return ref.watch(selectedMapProvider)[group] ?? nodes.first.name;
});

IpInfo addressOf(String name) {
  final index = nodes.indexWhere((node) => node.name == name);
  if (index < 0) return const IpInfo(ip: '192.0.2.25', countryCode: 'CN');
  return IpInfo(
    ip: '203.0.113.${18 + index}',
    countryCode: const ['HK', 'HK', 'JP', 'SG', 'KR', 'US'][index],
  );
}

class DemoRoutes extends RouteTracker {
  @override
  RouteState build() =>
      RouteState(synced: true, live: true, proxied: ref.watch(isStartProvider));
  @override
  void attach() {}
  @override
  void detach() {}
  @override
  void resync() {}
}

class DemoIp extends OutboundIpProbe {
  @override
  Future<Map<String, ProbeAnswer<IpInfo>>> probe(
    String target,
    RouteState route,
  ) async {
    return {
      target: ProbeAnswer(
        value: addressOf(
          target == routedOutbound ? ref.read(demoExit) : target,
        ),
        coreEpoch: route.coreEpoch,
        routeVersion: route.routeVersion,
      ),
    };
  }
}

class DemoActions extends CommonAction {
  @override
  void toggleRunning() {
    final running = !ref.read(isStartProvider);
    ref.read(runTimeProvider.notifier).value = running ? 0 : null;
    ref.read(trafficsProvider.notifier).clear();
    ref.read(totalTrafficProvider.notifier).value = const Traffic();
    ref
        .read(logsProvider.notifier)
        .add(Log.app(running ? '模拟连接已启动' : '模拟连接已停止'));
  }
}

class DemoProxies extends ProxiesAction {
  final _random = Random(21);
  @override
  void changeProxyDebounce(String groupName, String proxyName) {
    ref
        .read(profilesActionProvider.notifier)
        .updateCurrentSelectedMap(groupName, proxyName);
    ref
        .read(logsProvider.notifier)
        .add(Log.app('模拟切换 · $groupName → $proxyName'));
  }

  @override
  Future<void> changeProxy({
    required String groupName,
    required String proxyName,
  }) async {
    changeProxyDebounce(groupName, proxyName);
  }

  @override
  Future<void> updateGroups() async {}
  @override
  Future<void> proxyDelayTest(Proxy proxy, [String? testUrl]) =>
      delayTest([proxy], testUrl);
  @override
  Future<void> delayTestGroups(List<Group> groups) async {
    for (final group in groups) {
      await delayTest(group.all, group.testUrl);
    }
  }

  @override
  Future<void> delayTest(List<Proxy> proxies, [String? testUrl]) async {
    final url = ref.read(realTestUrlProvider(testUrl));
    await Future<void>.delayed(const Duration(milliseconds: 450));
    if (!ref.mounted) return;
    ref.read(delayDataSourceProvider.notifier).setDelays([
      for (final node in proxies)
        Delay(name: node.name, url: url, value: 18 + _random.nextInt(160)),
    ]);
    ref.read(sortNumProvider.notifier).add();
  }
}

class DemoSession {
  final container = ProviderContainer(
    overrides: [
      ...usageOverrides,
      packageIconSourceProvider.overrideWithValue(null),
      coreHandlerProvider.overrideWith(
        (ref) => CoreController.scoped(
          DemoData(
            () => ref.read(isStartProvider),
            () => ref.read(demoExit),
            () => addressOf(ref.read(demoExit)),
            ref.read(connectionBookProvider),
            (change) {
              final requests = ref.read(requestsProvider.notifier);
              requests.close(change.closed);
              requests.addRequests(change.opened);
            },
          ),
        ),
      ),
      profileGroupsCountProvider.overrideWith((ref, id) => Stream.value(1)),
      profilesProvider.overrideWith(
        () => MemoryProfiles([
          for (final id in [1, 2])
            Profile(
              id: id,
              label: id == 1 ? '模拟配置 · 日常' : '模拟配置 · 备用',
              currentGroupName: groupName,
              unfoldSet: const {groupName},
              selectedMap: {groupName: nodes[id == 1 ? 5 : 2].name},
              autoUpdate: false,
              lastUpdateDate: DateTime.now(),
              autoUpdateDuration: const Duration(days: 1),
            ),
        ]),
      ),
      scriptsProvider.overrideWith(MemoryScripts.new),
      globalRulesProvider.overrideWith(MemoryGlobalRules.new),
      iconSetsProvider.overrideWith(MemoryIconSets.new),
      clashProvidersProvider.overrideWith(MemoryClashProviders.new),
      mitmModulesProvider.overrideWith(MemoryMitmModules.new),
      commonActionProvider.overrideWith(DemoActions.new),
      proxiesActionProvider.overrideWith(DemoProxies.new),
      routeTrackerProvider.overrideWith(DemoRoutes.new),
      outboundIpProbeProvider.overrideWith(DemoIp.new),
      ipQualityProvider.overrideWith(
        (ref, ip) async => IpQuality(
          ip: ip,
          reports: [
            IpSourceReport(
              source: IpQualitySource.values.first,
              proxy: false,
              vpn: false,
              abuser: false,
              tor: false,
            ),
          ],
          type: IpType.hosting,
          organization: '模拟数据',
        ),
      ),
    ],
  );
  late final Timer _timer;
  final _random = Random(7);
  DemoSession() {
    // Keep the in-memory settings alive when their page leaves the tree.
    container.listen(configProvider, (_, _) {});
    navigationPort = navigation;
    globalState
      ..container = container
      ..appEnv = 'demo'
      ..packageInfo = PackageInfo(
        appName: 'FlClash Demo',
        packageName: 'com.flclash.ohos',
        version: '0.9.7',
        buildNumber: '1',
      );
    final read = container.read;
    read(appSettingProvider.notifier).update(
      (s) =>
          s.copyWith(locale: 'zh_CN', openLogs: false, trafficStatistics: true),
    );
    // Prism lifts this seed by three HCT tone units to #FF5E21 in dark mode.
    read(themeSettingProvider.notifier).update(
      (s) => s.copyWith(
        themeMode: ThemeMode.dark,
        primaryColor: defaultPrimaryColor,
      ),
    );
    read(
      networkSettingProvider.notifier,
    ).update((s) => s.copyWith(systemProxy: false));
    read(
      patchClashConfigProvider.notifier,
    ).update((s) => s.copyWith.tun(enable: true));
    read(currentProfileIdProvider.notifier).value = 1;
    read(groupsProvider.notifier).value = [
      const Group(
        name: '国内策略',
        type: GroupType.Selector,
        hidden: false,
        all: [
          Proxy(name: 'DIRECT', type: 'Direct'),
          ...nodes,
        ],
        now: 'DIRECT',
      ),
      Group(
        name: groupName,
        type: GroupType.Selector,
        hidden: false,
        all: nodes,
        now: nodes.first.name,
      ),
      Group(
        name: 'GLOBAL',
        type: GroupType.Selector,
        hidden: true,
        all: nodes,
        now: nodes.first.name,
      ),
    ];
    read(delayDataSourceProvider.notifier).setDelays([
      for (final (i, node) in nodes.indexed)
        Delay(
          name: node.name,
          url: read(realTestUrlProvider(null)),
          value: [24, 36, 59, 82, 106, 174][i],
        ),
    ]);
    read(coreStatusProvider.notifier).value = CoreStatus.connected;
    read(initProvider.notifier).value = true;
    read(localIpProvider.notifier).value = '192.0.2.25';
    read(logsProvider.notifier).add(Log.app('演示模式 · 未连接内核'));
    read(runTimeProvider.notifier).value = 0;
    for (var i = 0; i < 35; i++) {
      tick();
    }
    final data = read(coreHandlerProvider).api as DemoData;
    data.sync();
    container.listen(isStartProvider, (_, _) => data.sync());
    container.listen(demoExit, (_, _) {
      data.sync();
      refetchAddress();
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
  }

  void refetchAddress() => container
      .read(outboundIpProbeProvider.notifier)
      .refresh([routedOutbound]);

  void tick() {
    final read = container.read;
    final elapsed = read(runTimeProvider);
    if (elapsed == null) return;
    final sample = Traffic(
      up: 12000 + _random.nextInt(250000),
      down: 125000 + _random.nextInt(3500000),
    );
    final total = read(totalTrafficProvider);
    read(runTimeProvider.notifier).value = elapsed + 1000;
    read(totalTrafficProvider.notifier).value = Traffic(
      up: total.up + sample.up,
      down: total.down + sample.down,
    );
    read(requestCountProvider.notifier).value = read(requestCountProvider) + 2;
    read(dnsQueryCountProvider.notifier).value =
        read(dnsQueryCountProvider) + 1;
    read(trafficsProvider.notifier).addTraffic(sample);
  }

  void dispose() {
    _timer.cancel();
    container.dispose();
  }
}
