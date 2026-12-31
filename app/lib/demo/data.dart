import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/models/models.dart' show IpInfo;

class DemoData extends CoreBackend implements CoreApi {
  DemoData(this.running, this.selected, this.address, this.book, this.onChange);
  final bool Function() running;
  final String Function() selected;
  final IpInfo Function() address;
  final ConnectionBook book;
  final void Function(ConnectionChange) onChange;
  final _closed = <int>{};
  int _generation = 0;
  String? _exit;
  int _start = DateTime.now().millisecondsSinceEpoch;

  @override
  CoreApi get api => this;

  void sync() {
    final exit = running() ? selected() : null;
    if (_exit != exit) {
      _exit = exit;
      _generation += 6;
      _closed.clear();
      _start = DateTime.now().millisecondsSinceEpoch;
    }
    final snapshot = ConnectionSnapshot([
      if (running())
        for (var i = 1; i <= 6; i++)
          if (!_closed.contains(_generation + i))
            ConnectionInfo(
              id: _generation + i,
              start: _start,
              upload: 8192 * i,
              download: 240232 * i,
              host: 'demo$i.example.com',
              network: i.isEven ? 'tcp' : 'udp',
              process: const ['浏览器', '视频', '邮件'][i % 3],
              sourceIp: '192.0.2.25',
              sourcePort: 5000 + i,
              destinationIp: '192.0.2.$i',
              destinationPort: 443,
              inboundType: 'Tun',
              chains: [selected(), '国外策略'],
              rule: 'Match',
            ),
    ]);
    onChange(book.apply(ConnectionsReset(snapshot)));
  }

  @override
  Future<void> closeConnections({List<int>? ids}) async {
    _closed.addAll(ids ?? [for (var i = 1; i <= 6; i++) _generation + i]);
    sync();
  }

  @override
  Future<void> releaseMemory() async {}

  @override
  Future<CoreStats> stats({StatsView? view}) async =>
      const CoreStats(rss: 45000000);

  @override
  Future<List<ServiceItem>> checkServices(
    String proxy,
    List<String> names, {
    required int timeout,
    Duration? guard,
  }) async => [
    for (final (i, name) in names.indexed)
      ServiceItem(
        name: name,
        status: 'available',
        region: address().countryCode,
        ip: address().ip,
        delay: 28 + i * 7,
        chains: [selected()],
        stamp: const RouteStampDto(epoch: 0, version: 0),
        checkedAt: DateTime.now().millisecondsSinceEpoch,
      ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('演示模式不支持此操作 · ${invocation.memberName}');
}
