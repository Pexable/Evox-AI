import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/config/app_config.dart';
import 'core/providers.dart';
import 'core/storage/token_storage.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterForegroundTask.initCommunicationPort();
  final saved = await TokenStorage().serverUrl;
  runApp(
    ProviderScope(
      overrides: [
        initialServerUrlProvider
            .overrideWithValue(saved ?? AppConfig.defaultServerUrl),
      ],
      child: const EvoxApp(),
    ),
  );
}
