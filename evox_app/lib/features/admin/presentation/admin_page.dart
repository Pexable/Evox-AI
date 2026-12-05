import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/auth_controller.dart';
import 'activity_tab.dart';
import 'invites_tab.dart';
import 'system_tab.dart';
import 'tools_tab.dart';
import 'users_tab.dart';

/// Owner-only screen. The server checks the admin role on every call, so
/// hiding this screen from other users is only a convenience, not security.
class AdminPage extends ConsumerWidget {
  const AdminPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // If the session ends (e.g. token revoked), go back to the sign-in screen.
    ref.listen(authControllerProvider, (previous, next) {
      if (next.status != AuthStatus.authenticated) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    });

    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Admin panel'),
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'Users'),
              Tab(text: 'Invites'),
              Tab(text: 'Activity'),
              Tab(text: 'System'),
              Tab(text: 'Tools'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            UsersTab(),
            InvitesTab(),
            ActivityTab(),
            SystemTab(),
            ToolsTab(),
          ],
        ),
      ),
    );
  }
}
