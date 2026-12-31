import 'package:fl_clash/database/usage.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/usage.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

class DemoUsage extends UsageAction {
  @override
  Future<void> collect() async {}
}

List<UsageSum> _bars(int count) => [
  for (var i = 0; i < count; i++)
    UsageSum(
      proxyUp: 1024000 * (i % 4 + 1),
      proxyDown: 6000000 * ((i * 7) % 13 + 1),
      directUp: 310000 * (i % 7 + 1),
      directDown: 2300000 * (i % 6 + 1),
    ),
];

List<UsageRank> _rows(UsageDimension dimension) {
  final names = switch (dimension) {
    UsageDimension.app => ['浏览器', '视频', '邮件'],
    UsageDimension.node => ['洛杉矶 01', '东京 01', 'DIRECT'],
    UsageDimension.host => [
      'media.example.com',
      'www.example.org',
      'mail.example.net',
    ],
    UsageDimension.domain => ['example.com', 'example.org', 'example.net'],
  };
  return [
    for (final (i, name) in names.indexed)
      (name: name, up: 12000000 ~/ (i + 1), down: 238000000 ~/ (i + 1)),
  ];
}

final usageOverrides = <Override>[
  usageActionProvider.overrideWith(DemoUsage.new),
  usageBarsProvider.overrideWith(
    (ref, range) => Stream.value(_bars(range.barCount)),
  ),
  usageTopProvider.overrideWith(
    (ref, args) => Stream.value((rows: _rows(args.$1), count: 3)),
  ),
  usageRecentProvider.overrideWith(
    (ref) => Stream.value((today: DateTime.now(), days: _bars(7))),
  ),
  usageTotalProvider.overrideWith(
    (ref, args) => Stream.value(usageSumOf(_bars(7))),
  ),
  usageRecordedProvider.overrideWith((ref) => Stream.value(true)),
  usageNamesProvider.overrideWith(
    (ref, args) => Stream.value(
      _rows(args.$1).where((e) => e.name.contains(args.$4)).toList(),
    ),
  ),
  usageDetailProvider.overrideWith((ref, args) {
    final bars = _bars(args.$3.barCount);
    return Stream.value((
      sum: usageSumOf(bars),
      share: 55,
      bars: bars,
      parts: [for (final d in usageDetailDimensions(args.$1)) (d, _rows(d))],
    ));
  }),
];
