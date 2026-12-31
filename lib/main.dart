import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'core/sources/app_settings.dart';
import 'core/sources/channel_store.dart';
import 'ui/home_page.dart';

/// TeleView — account-free public Telegram channel viewer.
///
/// Entry point: loads the persistent channel store and app settings, then
/// shows the home screen. Tapping a channel opens its feed, backed by the
/// account-free WebPreviewSource (t.me/s/<username>).
void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final docDir = await getApplicationDocumentsDirectory();
  final store = ChannelStore(docDir.path);
  final settings = AppSettings(docDir.path);

  runApp(TeleViewApp(store: store, settings: settings));
}

class TeleViewApp extends StatefulWidget {
  final ChannelStore store;
  final AppSettings settings;
  const TeleViewApp({super.key, required this.store, required this.settings});

  @override
  State<TeleViewApp> createState() => _TeleViewAppState();
}

class _TeleViewAppState extends State<TeleViewApp> {
  ThemeMode _themeMode = ThemeMode.system;

  @override
  void initState() {
    super.initState();
    _syncThemeMode();
  }

  void _syncThemeMode() {
    final mode = widget.settings.themeMode;
    setState(() {
      _themeMode = mode == 'system'
          ? ThemeMode.system
          : mode == 'dark'
              ? ThemeMode.dark
              : ThemeMode.light;
    });
  }

  void _onThemeModeChanged(String mode) {
    widget.settings.themeMode = mode;
    _syncThemeMode();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TeleView',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF0B57D0),
        useMaterial3: true,
        appBarTheme: const AppBarTheme(centerTitle: true),
      ),
      darkTheme: ThemeData(
        colorSchemeSeed: const Color(0xFF0B57D0),
        useMaterial3: true,
        appBarTheme: const AppBarTheme(centerTitle: true),
      ),
      themeMode: _themeMode,
      home: HomePage(
        store: widget.store,
        settings: widget.settings,
        onThemeModeChanged: _onThemeModeChanged,
      ),
    );
  }
}
