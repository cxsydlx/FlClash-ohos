import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:fl_clash/demo/session.dart';
import 'package:fl_clash/main_demo.dart';
import 'package:fl_clash/views/views.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Offline mobile flow', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const font = String.fromEnvironment('PREVIEW_FONT');
    final key = GlobalKey();
    if (font.isNotEmpty) {
      await tester.runAsync(() async {
        final loader = FontLoader('Preview')
          ..addFont(
            File(font).readAsBytes().then((b) => ByteData.sublistView(b)),
          );
        await loader.load();
      });
    }
    await tester.pumpWidget(RepaintBoundary(key: key, child: const DemoRoot()));
    if (font.isNotEmpty) {
      globalState.container
          .read(themeSettingProvider.notifier)
          .update((s) => s.copyWith(fontFamily: 'Preview'));
    }
    Future<void> preview(String name) async {
      if (font.isEmpty) return;
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(
          pixelRatio: tester.view.physicalSize.width > 900 ? 0.85 : 1.5,
        );
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await Directory('build/preview').create(recursive: true);
        await File(
          'build/preview/$name.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }

    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await preview('home');
    expect(find.byType(DashboardView), findsOneWidget);
    final read = globalState.container.read;
    expect(read(totalTrafficProvider).down, greaterThan(0));
    read(commonActionProvider.notifier).toggleRunning();
    await tester.pump(const Duration(seconds: 1));
    expect(read(runTimeProvider), isNull);
    read(commonActionProvider.notifier).toggleRunning();
    for (final page in [
      PageLabel.proxies,
      PageLabel.profiles,
      PageLabel.tools,
      PageLabel.dashboard,
    ]) {
      read(currentPageLabelProvider.notifier).toPage(page);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(read(shownPageLabelProvider), page);
      await preview(page.name);
      if (page == PageLabel.proxies) {
        expect(find.byType(ProxiesView), findsOneWidget);
        final actions = read(proxiesActionProvider.notifier);
        actions.changeProxyDebounce(groupName, nodes[2].name);
        expect(
          read(currentProfileProvider)!.selectedMap[groupName],
          nodes[2].name,
        );
        final test = actions.delayTest(nodes);
        await tester.pump(const Duration(milliseconds: 500));
        await test;
        expect(read(sortNumProvider), greaterThan(0));
      } else if (page == PageLabel.profiles) {
        expect(find.byType(ProfilesView), findsOneWidget);
        read(currentProfileIdProvider.notifier).value = 2;
        await tester.pump();
        expect(read(currentProfileProvider)!.id, 2);
      } else if (page == PageLabel.tools) {
        expect(find.byType(ToolsView), findsOneWidget);
      }
    }
    tester.view.physicalSize = const Size(1400, 920);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.byType(DashboardView), findsOneWidget);
    expect(read(requestsProvider).activeSnapshot().active, hasLength(6));
    await preview('tablet');
    read(currentPageLabelProvider.notifier).toPage(PageLabel.requests);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.byType(RequestsView), findsOneWidget);
    await preview('requests');
    read(currentPageLabelProvider.notifier).toPage(PageLabel.usage);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.byType(UsageView), findsOneWidget);
    await preview('usage');
    final dark = genColorSchemeProvider(Brightness.dark);
    expect(read(dark).primary.toARGB32(), 0xffff5e21);
    final settings = read(themeSettingProvider.notifier);
    final orange = read(themeSettingProvider).primaryColor;
    settings.update((s) => s.copyWith(primaryColor: 0xff007aff));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(read(dark).primary.toARGB32(), isNot(0xffff5e21));
    settings.update((s) => s.copyWith(primaryColor: orange));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(read(dark).primary.toARGB32(), 0xffff5e21);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });
}
