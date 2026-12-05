import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/config/app_config.dart';
import 'core/navigation.dart';
import 'features/account/presentation/home_page.dart';
import 'features/auth/presentation/auth_controller.dart';
import 'features/auth/presentation/login_page.dart';

class EvoxApp extends ConsumerWidget {
  const EvoxApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);

    final Widget home;
    switch (auth.status) {
      case AuthStatus.unknown:
        home = const Scaffold(body: Center(child: CircularProgressIndicator()));
      case AuthStatus.unauthenticated:
        home = const LoginPage();
      case AuthStatus.authenticated:
        home = const HomePage();
    }

    return MaterialApp(
      navigatorKey: rootNavigatorKey,
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF00B8D4),
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
      home: home,
    );
  }
}
