import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

class AdminManagementPanel extends StatefulWidget {
  final String apiBaseUrl;
  final String token;

  const AdminManagementPanel({
    super.key,
    required this.apiBaseUrl,
    required this.token,
  });

  @override
  State<AdminManagementPanel> createState() => _AdminManagementPanelState();
}

class _AdminManagementPanelState extends State<AdminManagementPanel> {
  List<dynamic> _users = [];
  List<dynamic> _tools = [];
  bool _loading = false;

  final _userEmailCtrl = TextEditingController();
  final _userQuotaCtrl = TextEditingController(text: '200');
  String _userRole = 'user';
  bool _userAllowed = true;
  bool _userSuspended = false;

  final _toolNameCtrl = TextEditingController();
  final _toolDescCtrl = TextEditingController();
  final _toolUrlCtrl = TextEditingController();
  final _toolPermCtrl = TextEditingController();
  String _toolMethod = 'POST';
  bool _toolEnabled = true;

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${widget.token}',
      };

  @override
  void initState() {
    super.initState();
    _refreshAll();
  }

  Future<void> _refreshAll() async {
    setState(() => _loading = true);
    try {
      final uResp = await http.get(
        Uri.parse('${widget.apiBaseUrl}/api/v1/admin/users'),
        headers: _headers,
      );
      final tResp = await http.get(
        Uri.parse('${widget.apiBaseUrl}/api/v1/admin/tools'),
        headers: _headers,
      );
      if (uResp.statusCode == 200) {
        _users = jsonDecode(uResp.body)['users'] ?? [];
      }
      if (tResp.statusCode == 200) {
        _tools = jsonDecode(tResp.body)['tools'] ?? [];
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _saveUser() async {
    final email = _userEmailCtrl.text.trim();
    if (email.isEmpty) return;
    final resp = await http.post(
      Uri.parse('${widget.apiBaseUrl}/api/v1/admin/users'),
      headers: _headers,
      body: jsonEncode({
        'email': email,
        'role': _userRole,
        'allowed': _userAllowed,
        'suspended': _userSuspended,
        'daily_quota': int.tryParse(_userQuotaCtrl.text.trim()) ?? 200,
        'reset_usage': false,
      }),
    );
    if (resp.statusCode == 200) {
      _userEmailCtrl.clear();
      _toast('User saved: $email');
      await _refreshAll();
    } else {
      _toast('Error: ${resp.body}');
    }
  }

  Future<void> _patchUser(String email, Map<String, dynamic> patch) async {
    final resp = await http.patch(
      Uri.parse('${widget.apiBaseUrl}/api/v1/admin/users/${Uri.encodeComponent(email)}'),
      headers: _headers,
      body: jsonEncode(patch),
    );
    if (resp.statusCode == 200) {
      _toast('Updated $email');
      await _refreshAll();
    } else {
      _toast('Failed: ${resp.body}');
    }
  }

  Future<void> _resetUserQuota(String email) async {
    final resp = await http.post(
      Uri.parse('${widget.apiBaseUrl}/api/v1/admin/users/${Uri.encodeComponent(email)}/reset-quota'),
      headers: _headers,
    );
    if (resp.statusCode == 200) {
      _toast('Quota reset & unsuspended: $email');
      await _refreshAll();
    }
  }

  Future<void> _deleteUser(String email) async {
    final resp = await http.delete(
      Uri.parse('${widget.apiBaseUrl}/api/v1/admin/users/${Uri.encodeComponent(email)}'),
      headers: _headers,
    );
    if (resp.statusCode == 200) {
      _toast('Deleted user: $email');
      await _refreshAll();
    } else {
      _toast('Cannot delete: ${resp.body}');
    }
  }

  Future<void> _saveTool() async {
    final name = _toolNameCtrl.text.trim();
    final desc = _toolDescCtrl.text.trim();
    final url = _toolUrlCtrl.text.trim();
    if (name.isEmpty || desc.isEmpty || url.isEmpty) return;

    final resp = await http.post(
      Uri.parse('${widget.apiBaseUrl}/api/v1/admin/tools'),
      headers: _headers,
      body: jsonEncode({
        'name': name,
        'description': desc,
        'endpoint_url': url,
        'method': _toolMethod,
        'required_permission': _toolPermCtrl.text.trim().isEmpty ? null : _toolPermCtrl.text.trim().toUpperCase(),
        'enabled': _toolEnabled,
      }),
    );
    if (resp.statusCode == 200) {
      _toolNameCtrl.clear();
      _toolDescCtrl.clear();
      _toolUrlCtrl.clear();
      _toolPermCtrl.clear();
      _toast('Tool registered: $name');
      await _refreshAll();
    } else {
      _toast('Tool error: ${resp.body}');
    }
  }

  Future<void> _toggleTool(String name, bool enabled) async {
    final resp = await http.patch(
      Uri.parse('${widget.apiBaseUrl}/api/v1/admin/tools/${Uri.encodeComponent(name)}'),
      headers: _headers,
      body: jsonEncode({'enabled': enabled}),
    );
    if (resp.statusCode == 200) {
      _toast('Tool $name -> ${enabled ? "ENABLED" : "DISABLED"}');
      await _refreshAll();
    }
  }

  Future<void> _testTool(String name) async {
    final resp = await http.post(
      Uri.parse('${widget.apiBaseUrl}/api/v1/tools/${Uri.encodeComponent(name)}/execute'),
      headers: _headers,
      body: jsonEncode({'arguments': {'ping': true}}),
    );
    _toast('Test $name (${resp.statusCode}): ${resp.body}');
  }

  Future<void> _deleteTool(String name) async {
    final resp = await http.delete(
      Uri.parse('${widget.apiBaseUrl}/api/v1/admin/tools/${Uri.encodeComponent(name)}'),
      headers: _headers,
    );
    if (resp.statusCode == 200) {
      _toast('Deleted tool: $name');
      await _refreshAll();
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          Material(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: Row(
              children: [
                const Expanded(
                  child: TabBar(
                    tabs: [
                      Tab(icon: Icon(Icons.people), text: 'Users & Quotas'),
                      Tab(icon: Icon(Icons.build_circle), text: 'Dynamic Tools'),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh',
                  onPressed: _refreshAll,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
          ),
          if (_loading) const LinearProgressIndicator(),
          Expanded(
            child: TabBarView(
              children: [
                _buildUsersTab(),
                _buildToolsTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUsersTab() {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Add / Approve / Update User', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                TextField(
                  controller: _userEmailCtrl,
                  decoration: const InputDecoration(labelText: 'User Email', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _userQuotaCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Daily Quota', border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 8),
                    DropdownButton<String>(
                      value: _userRole,
                      items: const [
                        DropdownMenuItem(value: 'user', child: Text('Role: user')),
                        DropdownMenuItem(value: 'admin', child: Text('Role: admin')),
                      ],
                      onChanged: (v) => setState(() => _userRole = v ?? 'user'),
                    ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Whitelisted (Allowed)'),
                  value: _userAllowed,
                  onChanged: (v) => setState(() => _userAllowed = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Suspended (Kill-Switch)'),
                  value: _userSuspended,
                  onChanged: (v) => setState(() => _userSuspended = v),
                ),
                FilledButton.icon(
                  onPressed: _saveUser,
                  icon: const Icon(Icons.save),
                  label: const Text('Save User Policy'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text('Registered Users (${_users.length})', style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        ..._users.map((u) {
          final email = u['email'] as String;
          final allowed = u['allowed'] == true;
          final suspended = u['suspended'] == true;
          final used = u['used_today'] ?? 0;
          final quota = u['daily_quota'] ?? 0;
          final role = u['role'] ?? 'user';

          return Card(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '$email ($role)',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      Chip(
                        label: Text(
                          suspended
                              ? 'SUSPENDED'
                              : (allowed ? 'ACTIVE' : 'BLOCKED'),
                        ),
                      ),
                    ],
                  ),
                  Text('Usage Today: $used / $quota'),
                  Wrap(
                    spacing: 6,
                    children: [
                      OutlinedButton(
                        onPressed: () => _patchUser(email, {'allowed': !allowed}),
                        child: Text(allowed ? 'Revoke Access' : 'Approve'),
                      ),
                      OutlinedButton(
                        onPressed: () => _patchUser(email, {'suspended': !suspended}),
                        child: Text(suspended ? 'Unsuspend' : 'Suspend'),
                      ),
                      OutlinedButton(
                        onPressed: () => _resetUserQuota(email),
                        child: const Text('Reset Quota'),
                      ),
                      if (role != 'admin')
                        IconButton(
                          tooltip: 'Delete User',
                          onPressed: () => _deleteUser(email),
                          icon: const Icon(Icons.delete_outline, color: Colors.red),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildToolsTab() {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Register / Update Dynamic Tool', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                TextField(
                  controller: _toolNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Tool Name (e.g. flight_search)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _toolDescCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Tool Description (for AI Agent)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _toolUrlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Endpoint URL (https://... or internal://...)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    DropdownButton<String>(
                      value: _toolMethod,
                      items: const [
                        DropdownMenuItem(value: 'POST', child: Text('POST')),
                        DropdownMenuItem(value: 'GET', child: Text('GET')),
                        DropdownMenuItem(value: 'INTENT', child: Text('INTENT')),
                      ],
                      onChanged: (v) => setState(() => _toolMethod = v ?? 'POST'),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _toolPermCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Required Permission (optional)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Enabled Immediately'),
                  value: _toolEnabled,
                  onChanged: (v) => setState(() => _toolEnabled = v),
                ),
                FilledButton.icon(
                  onPressed: _saveTool,
                  icon: const Icon(Icons.add_circle_outline),
                  label: const Text('Register Dynamic Tool'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text('Registered Tools (${_tools.length})', style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        ..._tools.map((t) {
          final name = t['name'] as String;
          final enabled = t['enabled'] == true;
          return Card(
            child: ListTile(
              title: Text('$name (${t['method']})'),
              subtitle: Text('${t['description']}
Target: ${t['endpoint_url']}'),
              isThreeLine: true,
              trailing: Wrap(
                spacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Switch(
                    value: enabled,
                    onChanged: (v) => _toggleTool(name, v),
                  ),
                  IconButton(
                    tooltip: 'Test Tool',
                    onPressed: () => _testTool(name),
                    icon: const Icon(Icons.play_arrow),
                  ),
                  IconButton(
                    tooltip: 'Delete Tool',
                    onPressed: () => _deleteTool(name),
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}
