import 'dart:async';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/manager/manager.dart';
import 'package:fl_clash/pages/home.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/views/disclaimer.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'host.dart';

class FlClashApp extends StatelessWidget {
  const FlClashApp({super.key});
  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (_, ref, child) {
        final locale = ref.watch(
          appSettingProvider.select((state) => state.locale),
        );
        final themeProps = ref.watch(themeSettingProvider);
        final textScale = themeProps.textScale;
        final prismApp = PrismApp(
          debugShowCheckedModeBanner: false,
          navigatorKey: globalState.navigatorKey,
          onNavigationNotification: (_) => true,
          localizationsDelegates: const [
            appLocalizationsDelegate,
            AppUiLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          builder: (context, child) {
            return LocaleManager(child: ThemeManager(child: child!));
          },
          title: appName,
          locale: getLocaleForString(locale),
          supportedLocales: AppLocalizations.supportedLocales,
          themeMode: themeProps.themeMode,
          theme: watchAppTheme(ref, Brightness.light),
          darkTheme: watchAppTheme(ref, Brightness.dark),
          textScale: textScale.enable ? textScale.scale : null,
          minTextScale: minTextScale,
          maxTextScale: maxTextScale,
          liquidGlass: switch (themeProps.liquidGlass) {
            LiquidGlassMode.none => null,
            LiquidGlassMode.ultra => LiquidGlassQuality.ultra,
            LiquidGlassMode.standard => LiquidGlassQuality.standard,
          },
          emojiFont: (family: FontFamily.twEmoji.value, pattern: emojiPattern),
          stackedBanners: !ref.watch(isMobileViewProvider),
          bannerTopInset: ref.watch(overlayTopOffsetProvider),
          remoteFocus: system.isTV,

          onGenerateRoute: (settings) => HomeRoute(
            settings: settings,
            builder: (_) => KeyboardInsetHold(child: child!),
          ),
        );
        return _HarmonyDisclaimerGate(child: prismApp);
      },
      child: const HomePage(),
    );
  }
}

/// Shows the first-launch disclaimer that the desktop/mobile bootstrap asks
/// before the app becomes usable. HarmonySession boots without Bootstrap, so
/// the gate lives here and keeps the app covered until consent is accepted.
class _HarmonyDisclaimerGate extends ConsumerStatefulWidget {
  const _HarmonyDisclaimerGate({required this.child});

  final Widget child;

  @override
  ConsumerState<_HarmonyDisclaimerGate> createState() =>
      _HarmonyDisclaimerGateState();
}

class _HarmonyDisclaimerGateState
    extends ConsumerState<_HarmonyDisclaimerGate> {
  bool _requesting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(_showIfNeeded);
  }

  void _showIfNeeded(Duration _) {
    if (!mounted || _requesting) return;
    final accepted = ref.read(appSettingProvider).acceptedDisclaimerVersion;
    if (accepted >= disclaimerVersion) return;
    if (rootNavigatorKey.currentContext == null) {
      WidgetsBinding.instance.addPostFrameCallback(_showIfNeeded);
      return;
    }
    _requesting = true;
    unawaited(_ask());
  }

  Future<void> _ask() async {
    final accepted = await requestDisclaimerConsent();
    if (!mounted) return;
    if (accepted) {
      ref
          .read(appSettingProvider.notifier)
          .update(
            (state) => state.copyWith(
              acceptedDisclaimerVersion: disclaimerVersion,
            ),
          );
      return;
    }
    try {
      await platform.invokeMethod('exitApp');
    } catch (_) {}
    if (!mounted) return;
    _requesting = false;
    WidgetsBinding.instance.addPostFrameCallback(_showIfNeeded);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
