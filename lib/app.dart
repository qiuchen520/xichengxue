import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'screens/home_screen.dart';
import 'state/app_state.dart';
import 'theme.dart';
import 'widgets/common.dart';

class XichengxueApp extends StatefulWidget {
  final AppState state;

  const XichengxueApp({super.key, required this.state});

  @override
  State<XichengxueApp> createState() => _XichengxueAppState();
}

class _XichengxueAppState extends State<XichengxueApp> {
  StreamSubscription<String>? _toastSub;
  final GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    _toastSub = widget.state.toasts.listen((msg) {
      final ctx = _navKey.currentContext;
      if (ctx != null) showSnack(ctx, msg);
    });
  }

  @override
  void dispose() {
    _toastSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<AppState>.value(
      value: widget.state,
      child: Consumer<AppState>(
        builder: (context, state, _) {
          final s = state.data.settings;
          final platformDark = WidgetsBinding
                  .instance.platformDispatcher.platformBrightness ==
              Brightness.dark;
          final dark = s.themeMode == 'dark' ||
              (s.themeMode == 'system' && platformDark);
          final palette = buildPalette(
            s.paletteId,
            dark: dark,
            highContrast: s.highContrast,
          );
          return MaterialApp(
            title: '曦城学',
            debugShowCheckedModeBanner: false,
            navigatorKey: _navKey,
            theme: buildAppTheme(
              dark: dark,
              highContrast: s.highContrast,
              paletteId: s.paletteId,
            ),
            builder: (context, child) {
              final mq = MediaQuery.of(context);
              final scale = s.fontScale.clamp(0.85, 1.4).toDouble();
              return MediaQuery(
                data: mq.copyWith(textScaler: TextScaler.linear(scale)),
                child: ColoredBox(
                  color: palette.bg,
                  child: child ?? const SizedBox.shrink(),
                ),
              );
            },
            home: const HomeScreen(),
          );
        },
      ),
    );
  }
}
