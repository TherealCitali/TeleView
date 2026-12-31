import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'core/sources/channel_store.dart';
import 'ui/home_page.dart';

/// TeleView — account-free public Telegram channel viewer.
///
/// Entry point: loads the persistent channel store and shows the home
/// screen. Tapping a channel opens its feed, backed by the account-free
/// WebPreviewSource (t.me/s/<username>).
void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final docDir = await getApplicationDocumentsDirectory();
  final store = ChannelStore(docDir.path);

  runApp(TeleViewApp(store: store));
}

class TeleViewApp extends StatelessWidget {
  final ChannelStore store;
  const TeleViewApp({super.key, required this.store});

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
      home: HomePage(store: store),
    );
  }
}
