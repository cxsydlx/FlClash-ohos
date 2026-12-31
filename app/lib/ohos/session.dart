import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/database/database.dart' show database;
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/actions/setup_profile.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/navigation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:prism_ui/prism_ui.dart' show ThemeMode;
import 'host.dart';
import 'profile.dart';

class HarmonyProfiles extends ProfilesAction {
  @override
  Future<void> addProfileFormFile() async {
    await globalState.safeRun(() async {
      final path = await platform.invokeMethod<String>('pick');
      if (path == null) return;
      final file = File(path);
      try {
        await saveContent(
          Profile.normal(
            label: '本地配置 ${DateTime.now().millisecondsSinceEpoch}',
          ),
          await file.readAsBytes(),
        );
        globalState.navigatorKey.currentState?.popUntil((r) => r.isFirst);
        ref.read(currentPageLabelProvider.notifier).toProfiles();
      } finally {
        await file.safeDelete();
      }
    });
  }

  @override
  Future<void> clearEffect(int profileId) async {}
}

class HarmonySetup extends SetupAction {
  final HarmonySession session;
  HarmonySetup(this.session);
  @override
  Future<bool> setRunning(bool running, {bool initialize = false}) =>
      session.enqueue(() => session.run(running));
  @override
  Future<bool> applyProfile({bool silence = false, bool force = false}) =>
      session.enqueue(session.apply);
  @override
  void autoApplyProfile() => session.refresh();
  @override
  Future<String> getProfileWithId(int profileId) async {
    final profile = ref.read(profileProvider(profileId));
    if (profile == null) throw StateError('未找到配置');
    if (profile.type != ProfileType.custom) {
      return (await profile.file).readAsString();
    }
    final builder = SetupProfileBuilder(
      () => ref,
      () => ref.read(coreHandlerProvider),
    );
    final source = setupStateProvider(profileId);
    final keep = session.container.listen(source, (_, _) {});
    try {
      final path = await builder.writeCustomSource(
        await ref.read(source.future),
      );
      return await File(path).readAsString();
    } finally {
      keep.close();
    }
  }
}

class HarmonySession {
  final HarmonyBackend backend;
  final Config config;
  HarmonySession(this.backend, this.config);
  late final container = ProviderContainer(
    overrides: [
      ...buildConfigOverrides(config),
      packageIconSourceProvider.overrideWithValue(null),
      coreHandlerProvider.overrideWith((_) => CoreController.scoped(backend)),
      profilesActionProvider.overrideWith(HarmonyProfiles.new),
      setupActionProvider.overrideWith(() => HarmonySetup(this)),
    ],
  );
  late final read = container.read;
  Future<void> _tail = Future.value();
  Future<bool> enqueue(Future<bool> Function() task) {
    final result = _tail.then((_) => task());
    _tail = result.then<void>((_) {}, onError: (Object e) {});
    return result;
  }

  Timer? debounce;
  void refresh() {
    debounce?.cancel();
    debounce = Timer(
      const Duration(milliseconds: 300),
      () => globalState.safeRun(() => enqueue(apply)),
    );
  }

  static Future<HarmonySession> boot({
    Future<HarmonyBackend> Function(String) open = HarmonyBackend.open,
  }) async {
    final home = (await platform.invokeMethod<String>('home'))!;
    AppPath.bindHarmony(Directory(home));
    navigationPort = navigation;
    globalState
      ..appEnv = 'ohos'
      ..packageInfo = PackageInfo(
        appName: appName,
        packageName: 'com.flclash.ohos',
        version: '0.9.7',
        buildNumber: '1',
      );
    request.attach(proxyFor: (_) => 'DIRECT', userAgent: () => globalState.ua);
    final settings = File('$home/settings.json');
    final config = await settings.exists()
        ? Config.fromJson(jsonDecode(await settings.readAsString()))
        : const Config(
            themeProps: ThemeProps(
              themeMode: ThemeMode.dark,
              primaryColor: defaultPrimaryColor,
            ),
            appSettingProps: AppSettingProps(locale: 'zh_CN'),
            networkProps: NetworkProps(systemProxy: false),
          );
    await CoreController.initGeo();
    final backend = await open(home);
    final session = HarmonySession(backend, config);
    try {
      await session.init(settings);
      return session;
    } catch (_) {
      session.container.dispose();
      await backend.close();
      rethrow;
    }
  }

  void log(Object e) => read(logsProvider.notifier).add(Log.app(e.toString()));
  Future<void> init(File settings) async {
    globalState.container = container;
    logPort = globalState.addLog;
    unawaited(
      read(systemActionProvider.notifier).updateLocalIp().catchError(log),
    );
    var saving = Future<void>.value();
    container.listen(configProvider, (_, next) {
      saving = saving
          .then(
            (_) => settings.writeAsStringAtomically(jsonEncode(next.toJson())),
          )
          .catchError(log);
    });
    container.listen(profilesProvider, (_, _) {});
    await read(profilesStreamProvider.future);
    if (read(profilesProvider).isEmpty && !await settings.exists()) {
      final profile = Profile.normal(label: '本地直连');
      await (await profile.file).writeAsStringAtomically(directProfile);
      read(profilesActionProvider.notifier).putProfile(profile);
    }
    if (read(currentProfileProvider) == null) {
      read(currentProfileIdProvider.notifier).value = read(
        profilesProvider,
      ).firstOrNull?.id;
    }
    read(coreStatusProvider.notifier).value = CoreStatus.connected;
    read(initProvider.notifier).value = true;
    if (await backend.marker.exists()) {
      try {
        await backend.connectExtension();
        if ((await backend.api.engineStatus()).state == EngineState.running) {
          startFeeds();
        } else {
          await backend.stopExtension();
        }
      } catch (e) {
        log(e);
        try {
          await backend.stopExtension();
        } catch (e) {
          log(e);
        }
      }
    }
    if (!read(isStartProvider) && read(currentProfileProvider) != null) {
      try {
        await apply();
      } catch (e) {
        log(e);
      }
    }
    container.listen(
      currentProfileProvider.select((p) => (p?.id, p?.lastUpdateDate)),
      (_, _) => refresh(),
    );
    container.listen(patchClashConfigProvider, (old, next) {
      if (old != null &&
          old.mode != next.mode &&
          old.copyWith(mode: next.mode) == next &&
          read(currentProfileProvider) != null) {
        unawaited(
          globalState.safeRun(
            () => enqueue(() async {
              await backend.api.patchConfig(
                ConfigPatch(mode: read(patchClashConfigProvider).mode.name),
              );
              return true;
            }),
          ),
        );
      } else {
        refresh();
      }
    });
    container.listen(
      networkSettingProvider.select((v) => v.authentication),
      (_, _) => refresh(),
    );
    container.listen(vpnSettingProvider.select((v) => v.enable), (_, _) {
      if (read(isStartProvider)) {
        unawaited(
          globalState.safeRun(
            () => enqueue(() async {
              await run(false);
              return run(true);
            }),
          ),
        );
      }
    });
  }

  Future<bool> apply() async {
    final profile = read(currentProfileProvider);
    if (profile == null) {
      if (read(isStartProvider)) await run(false);
      read(groupsProvider.notifier).value = [];
      globalState.harmonyCounts = null;
      return false;
    }
    final source = await read(
      setupActionProvider.notifier,
    ).getProfileWithId(profile.id);
    final patch = read(
      patchClashConfigProvider,
    ).forTrafficStatistics(read(appSettingProvider).trafficStatistics);
    final vpn = backend.vpn != null;
    final overrides = profile.overrides;
    final dnsKeys = overrides.dnsOverrideKeys
        .where(
          (key) =>
              key != DnsOverrideKey.nameserver ||
              overrides.dns.nameserver.isNotEmpty,
        )
        .toSet();
    final rules = <String>[];
    if (profile.type != ProfileType.custom) {
      for (final rule
          in await database.rulesDao.queryAddedRules(profile.id).get()) {
        final target = profile.exitTargets[rule.ruleTarget];
        rules.add(
          rule.customExit && target != null
              ? rule.copyWith(ruleTarget: target, customExit: false).rawValue
              : rule.rawValue,
        );
      }
    }
    final network = read(networkSettingProvider);
    final data = prepareProfile(
      source,
      port: patch.mixedPort,
      mode: patch.mode.name,
      lan: patch.allowLan,
      credentials: network.authentication.credentials,
      appendSystemDns: network.appendSystemDns,
      addedRules: rules,
      overrides: {
        ...patch.generalOverrideJson,
        'log-level': patch.logLevel.name,
        'keep-alive-interval': patch.keepAliveInterval,
        'keep-alive-idle': patch.keepAliveIdle,
        'disable-keep-alive': patch.disableKeepAlive,
        'find-process-mode': patch.findProcessMode.name,
        'geo-auto-update': patch.geoAutoUpdate,
        'geo-update-interval': patch.geoUpdateInterval,
        'geox-url': patch.geoXUrl.raw,
        'global-ua': patch.globalUa.takeFirstValid([globalState.ua]),
        if (patch.hosts.isNotEmpty)
          'hosts': {
            for (final entry in patch.hosts.entries)
              entry.key: entry.value.splitByMultipleSeparators,
          },
        if (dnsKeys.isNotEmpty)
          'dns': overrides.dns.overrideJson(dnsKeys),
        if (overrides.ntpOverrideKeys.isNotEmpty)
          'ntp': overrides.ntp.overrideJson(overrides.ntpOverrideKeys),
        if (overrides.snifferOverrideKeys.isNotEmpty)
          'sniffer': overrides.sniffer.overrideJson(
            overrides.snifferOverrideKeys,
          ),
      },
    );
    final root = vpn ? '${backend.home}/vpn' : backend.home;
    final file = File('$root/active.yaml');
    await file.writeAsStringAtomically(jsonEncode(data));
    final issues = await backend.active.client.call<List>(
      'config.validate',
      params: {
        'profile': {'path': file.path},
      },
      decode: (r) => (r as Map)['issues'] as List,
    );
    if (issues.isNotEmpty) {
      throw FormatException(issues.map((e) => e['message']).join('\n'));
    }
    await backend.active.client.call<void>(
      'config.apply',
      params: {
        'source': {
          'whole': {
            'path': file.path,
            'selection': profile.selectedMap,
            'label': profile.realLabel,
          },
        },
      },
      decode: (value) {
        for (final warning in (value as Map)['warnings'] as List? ?? []) {
          log(warning);
        }
      },
      timeout: const Duration(seconds: 45),
    );
    int count(String key) => (data[key] as List?)?.length ?? 0;
    globalState.harmonyCounts = (
      groups: count('proxy-groups'),
      proxies: count('proxies'),
      rules: count('rules'),
    );
    final groups = read(proxiesActionProvider.notifier);
    groups.closeGroupsFeed();
    groups.openGroupsFeed();
    return true;
  }

  Future<bool> run(bool enabled) async {
    if (enabled == read(isStartProvider)) return true;
    if (!enabled) {
      await stop();
      if (read(currentProfileProvider) != null) await apply();
      return true;
    }
    if (read(currentProfileProvider) == null) {
      read(currentPageLabelProvider.notifier).toProfiles();
      throw StateError('请先导入并选择配置');
    }
    try {
      int? handle;
      if (read(vpnSettingProvider).enable) {
        final dir = await Directory(
          '${backend.home}/vpn',
        ).create(recursive: true);
        for (final name in [MMDB, GEOSITE]) {
          final src = File('${backend.home}/$name');
          if (await src.exists() && !await File('${dir.path}/$name').exists()) {
            await src.copy('${dir.path}/$name');
          }
        }
        read(proxiesActionProvider.notifier).closeGroupsFeed();
        handle = await backend.requestTunnel();
      }
      if (!await apply()) throw StateError('配置已被删除');
      await backend.api.startEngine();
      if (handle != null) await backend.attachTunnel(handle);
      final status = await backend.api.engineStatus();
      if (status.state != EngineState.running || status.faults.isNotEmpty) {
        throw StateError(
          status.faults.isEmpty ? '内核未运行' : status.faults.first.message,
        );
      }
      startFeeds();
      return true;
    } catch (_) {
      try {
        await stop();
      } catch (e) {
        log(e);
      }
      rethrow;
    }
  }

  final feeds = <StreamSubscription<dynamic>>[];
  Timer? clock;
  void startFeeds() {
    final api = backend.api;
    read(runTimeProvider.notifier).value = 0;
    read(routeTrackerProvider.notifier).resync();
    read(connectionBookProvider).clear();
    read(requestCountProvider.notifier).value = 0;
    read(dnsQueryCountProvider.notifier).value = 0;
    feeds.add(
      api.watchEngineStatus().listen((status) {
        if (status.state == EngineState.failed && backend.api == api) {
          log(status.kind ?? '内核运行异常');
          unawaited(globalState.safeRun(() => enqueue(() => run(false))));
        }
      }, onError: (Object error) {
        log(error);
        if (backend.api == api) {
          unawaited(globalState.safeRun(() => enqueue(() => run(false))));
        }
      }),
    );
    final watch = Stopwatch()..start();
    clock = Timer.periodic(const Duration(seconds: 1), (timer) {
      read(runTimeProvider.notifier).value = watch.elapsedMilliseconds;
      if (timer.tick % 10 == 0 && read(appSettingProvider).trafficStatistics) {
        unawaited(read(usageActionProvider.notifier).collect().catchError(log));
      }
    });
    read(commonActionProvider.notifier).setTrafficFeed(TrafficFeed.everySecond);
    read(proxiesActionProvider.notifier).closeGroupsFeed();
    read(proxiesActionProvider.notifier).openGroupsFeed();
    read(requestsProvider.notifier).startOver();
    read(dnsQueriesProvider.notifier).startOver();
    feeds.add(
      api.watchConnections(maxBatchMs: 250, counters: true).listen((update) {
        final change = read(connectionBookProvider).apply(update);
        read(requestsProvider.notifier).update((requests) {
          final next = requests
              .open(change.opened)
              .updateTraffic(change.counters);
          return change.closed.isEmpty
              ? next
              : next.close(change.closed, DateTime.now(), ends: change.ended);
        });
        read(
          requestCountProvider.notifier,
        ).update((v) => v + change.opened.length);
      }, onError: log),
    );
    feeds.add(
      api.watchDns().listen((batch) {
        read(
          dnsQueriesProvider.notifier,
        ).addQueries(batch.entries.map(dnsQueryOf).toList());
        read(
          dnsQueryCountProvider.notifier,
        ).update((v) => v + batch.entries.length + batch.dropped);
      }, onError: log),
    );
    feeds.add(
      api.watchLogs().listen((batch) {
        read(
          logsProvider.notifier,
        ).update((logs) => logs.appendAll(batch.map(logOf).toList()));
      }, onError: log),
    );
    final extension = backend.vpn;
    if (extension != null) {
      feeds.add(
        extension.channel.events.listen((_) {
          if (extension.channel.generation == null &&
              backend.vpn == extension) {
            unawaited(globalState.safeRun(() => enqueue(() => run(false))));
          }
        }),
      );
    }
  }

  Future<void> stop() async {
    clock?.cancel();
    read(commonActionProvider.notifier).setTrafficFeed(TrafficFeed.off);
    read(proxiesActionProvider.notifier).closeGroupsFeed();
    read(runTimeProvider.notifier).value = null;
    for (final feed in feeds) {
      unawaited(feed.cancel());
    }
    feeds.clear();
    try {
      if (backend.active.channel.generation != null) {
        if (read(appSettingProvider).trafficStatistics) {
          await read(
            usageActionProvider.notifier,
          ).collectLast().catchError(log);
        }
        if (backend.vpn != null) {
          try {
            await backend.active.client.call<void>('tun.stop', decode: (_) {});
          } catch (e) {
            log(e);
          }
        }
        await backend.api.stopEngine();
      }
    } finally {
      if (backend.vpn != null) await backend.stopExtension();
      read(routeTrackerProvider.notifier).resync();
      read(connectionBookProvider).clear();
    }
  }
}
