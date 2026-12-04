import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'features/admin/admin_management_panel.dart';

const String kApiBaseUrl = String.fromEnvironment(
  'EVOX_API_BASE_URL',
  defaultValue: 'http://10.0.2.2:8000',
);

void main() {
  runApp(const EvoxAiApp());
}

class EvoxAiApp extends StatelessWidget {
  const EvoxAiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EVOX AI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: Colors.indigo,
        useMaterial3: true,
      ),
      home: const EvoxHomeShell(),
    );
  }
}

class EvoxHomeShell extends StatefulWidget {
  const EvoxHomeShell({super.key});

  @override
  State<EvoxHomeShell> createState() => _EvoxHomeShellState();
}

class _EvoxHomeShellState extends State<EvoxHomeShell> {
  static const MethodChannel _deviceBridge = MethodChannel('com.evox.ai/device_bridge');

  final TextEditingController _emailController = TextEditingController(text: 'owner@evox.ai');
  final TextEditingController _msgController = TextEditingController();

  String? _token;
  String _role = 'guest';
  int _quotaRemaining = 0;
  int _tabIndex = 0;
  bool _autonomousMode = false;
  String _selectedProvider = 'auto';
  final List<Map<String, String>> _messages = [];
  List<dynamic> _tripSteps = [];

  Future<void> _login() async {
    final resp = await http.post(
      Uri.parse('$kApiBaseUrl/api/v1/auth/login'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': _emailController.text.trim()}),
    );
    if (resp.statusCode == 200) {
      final data = jsonDecode(resp.body);
      setState(() {
        _token = data['access_token'];
        _role = data['role'] ?? 'user';
        _quotaRemaining = (data['daily_quota'] ?? 0) - (data['used_today'] ?? 0);
      });
    } else {
      final err = jsonDecode(resp.body);
      _showSnack(err['detail'] ?? 'Login failed');
    }
  }

  Future<void> _sendMessage([String? overrideText]) async {
    final text = (overrideText ?? _msgController.text).trim();
    if (text.isEmpty || _token == null) return;
    if (overrideText == null) _msgController.clear();

    setState(() => _messages.add({'sender': 'user', 'text': text}));

    if (text.contains('ক্যামেরা অন') || text.toLowerCase().contains('camera on')) {
      try {
        await _deviceBridge.invokeMethod('handleVoiceCommand', {'phrase': text});
      } catch (_) {}
    }

    final resp = await http.post(
      Uri.parse('$kApiBaseUrl/api/v1/chat'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $_token',
      },
      body: jsonEncode({
        'message': text,
        'preferred_provider': _selectedProvider,
        'autonomous_mode': _autonomousMode,
      }),
    );

    if (resp.statusCode == 200) {
      final data = jsonDecode(resp.body);
      setState(() {
        _messages.add({
          'sender': 'evox (${data['provider_used']})',
          'text': data['reply'] ?? '',
        });
        _quotaRemaining = data['remaining_quota'] ?? _quotaRemaining;
        if (data['planned_steps'] != null && (data['planned_steps'] as List).isNotEmpty) {
          _tripSteps = data['planned_steps'];
        }
      });
    } else {
      _showSnack('Request failed (${resp.statusCode})');
    }
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    if (_token == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('EVOX AI — Learn. Adapt. Evolve.')),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text(
                'Authorized Email Access Required',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _emailController,
                decoration: const InputDecoration(
                  labelText: 'Whitelisted Email',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _login,
                child: const Text('Activate EVOX AI'),
              ),
            ],
          ),
        ),
      );
    }

    final pages = [
      _buildChatTab(),
      _buildPlannerTab(),
      if (_role == 'admin')
        AdminManagementPanel(
          apiBaseUrl: kApiBaseUrl,
          token: _token!,
        ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text('EVOX AI ($_role) • Quota: $_quotaRemaining'),
        actions: [
          Row(
            children: [
              const Text('Auto'),
              Switch(
                value: _autonomousMode,
                onChanged: (v) => setState(() => _autonomousMode = v),
              ),
            ],
          ),
        ],
      ),
      body: pages[_tabIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
        destinations: [
          const NavigationDestination(icon: Icon(Icons.chat), label: 'Agent'),
          const NavigationDestination(icon: Icon(Icons.map), label: 'Planner'),
          if (_role == 'admin')
            const NavigationDestination(icon: Icon(Icons.admin_panel_settings), label: 'Admin'),
        ],
      ),
    );
  }

  Widget _buildChatTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              DropdownButton<String>(
                value: _selectedProvider,
                items: const [
                  DropdownMenuItem(value: 'auto', child: Text('LLM: Auto')),
                  DropdownMenuItem(value: 'gemini', child: Text('Gemini')),
                  DropdownMenuItem(value: 'openai', child: Text('OpenAI')),
                  DropdownMenuItem(value: 'claude', child: Text('Claude')),
                ],
                onChanged: (v) => setState(() => _selectedProvider = v ?? 'auto'),
              ),
              const Spacer(),
              OutlinedButton.icon(
                onPressed: () => _sendMessage('ক্যামেরা অন'),
                icon: const Icon(Icons.camera_alt),
                label: const Text('ক্যামেরা অন'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: _messages.length,
            itemBuilder: (_, i) {
              final m = _messages[i];
              return Card(
                child: ListTile(
                  title: Text(m['sender'] ?? ''),
                  subtitle: Text(m['text'] ?? ''),
                ),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _msgController,
                  decoration: const InputDecoration(
                    hintText: 'Ask EVOX AI or say "ক্যামেরা অন"...',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _sendMessage(),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: () => _sendMessage(),
                icon: const Icon(Icons.send),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPlannerTab() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton.icon(
            onPressed: () => _sendMessage('আমরা কক্সবাজার যাবো আমাদের জন্য প্ল্যান করো'),
            icon: const Icon(Icons.beach_access),
            label: const Text("Plan Cox's Bazar Trip (with Confirmation Gate)"),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: ListView.builder(
              itemCount: _tripSteps.length,
              itemBuilder: (_, idx) {
                final s = _tripSteps[idx];
                return Card(
                  child: ListTile(
                    title: Text("Step ${s['step']}: ${s['phase']}"),
                    subtitle: Text("${s['details']}
Est. Cost: BDT ${s['estimated_cost_bdt']}"),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
