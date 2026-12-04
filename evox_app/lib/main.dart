import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/config/app_config.dart';
import 'core/providers.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const EvoxAiApp());
}

/// Root provider scope. Keeping this wrapper separate also makes the app easy
/// to embed in tests with repository overrides.
class EvoxAiApp extends StatelessWidget {
  const EvoxAiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        initialServerUrlProvider.overrideWithValue(AppConfig.defaultServerUrl),
      ],
      child: const EvoxApp(),
    );
  }
}
