import 'package:flutter/material.dart';

import 'core/sources/widget_cache.dart';
import 'core/sources/widget_source.dart';

/// TeleView — account-free public Telegram channel/group viewer.
///
/// Entry point. The full feed UI (M2) will wire [WidgetSource] into a
/// channel page; this launcher currently verifies the core stack loads.
void main() {
  runApp(const TeleViewApp());
}

class TeleViewApp extends StatelessWidget {
  const TeleViewApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TeleView',
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF0B57D0),
        useMaterial3: true,
      ),
      home: const SplashPage(),
    );
  }
}

class SplashPage extends StatelessWidget {
  const SplashPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.send, size: 72, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 16),
            const Text(
              'TeleView',
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            const Text(
              'Account-free Telegram viewer',
              style: TextStyle(fontSize: 14, color: Colors.black54),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () {
                // M2: open the channel feed page backed by WidgetSource.
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Feed UI coming in M2')),
                );
              },
              icon: const Icon(Icons.arrow_forward),
              label: const Text('Open feed'),
            ),
          ],
        ),
      ),
    );
  }
}
