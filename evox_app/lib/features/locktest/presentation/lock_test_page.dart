import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/operator/lock_test_platform.dart';
import '../../../core/providers.dart';

/// Step 1 of "scheduled messages": can EVOX wake the phone and open the lock screen?
class LockTestPage extends ConsumerStatefulWidget {
  const LockTestPage({super.key});

  @override
  ConsumerState<LockTestPage> createState() => _LockTestPageState();
}

class _LockTestPageState extends ConsumerState<LockTestPage> {
  final _pin = TextEditingController();
  bool _hasPin = false;
  String _log = '';
  String? _message;

  LockTestPlatform get _platform => ref.read(lockTestProvider);

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final has = await _platform.hasPin();
    final log = await _platform.log();
    if (mounted) setState(() {
      _hasPin = has;
      _log = log;
    });
  }

  Future<void> _save() async {
    final ok = await _platform.savePin(_pin.text.trim());
    _pin.clear();
    setState(() => _message = ok ? 'PIN এই ফোনে এনক্রিপ্ট করে রাখা হয়েছে।' : 'PIN ৪ থেকে ৮টি সংখ্যার হতে হবে।');
    await _refresh();
  }

  Future<void> _delete() async {
    await _platform.deletePin();
    setState(() => _message = 'PIN মুছে ফেলা হয়েছে।');
    await _refresh();
  }

  Future<void> _start() async {
    final ok = await _platform.startTest(delaySeconds: 20);
    setState(() => _message = ok
        ? 'শুরু হয়েছে। এখনই পাওয়ার বোতাম চেপে ফোন লক করুন, ২০ সেকেন্ড পর EVOX খোলার চেষ্টা করবে। '
            'নিজে খুলে এখানে ফিরে "ফলাফল দেখুন" চাপুন।'
        : 'শুরু করা যায়নি: Accessibility চালু আছে কি না আর PIN সেভ আছে কি না দেখুন।');
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('লক-স্ক্রিন টেস্ট')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'EVOX কি লক করা ফোন নিজে খুলতে পারে, সেটা দেখার পরীক্ষা। PIN শুধু এই ফোনে, Android Keystore দিয়ে '
            'এনক্রিপ্ট করা থাকে। সার্ভার বা AI-তে কখনো যায় না। যেকোনো সময় মুছে দিতে পারবেন।',
          ),
          const SizedBox(height: 12),
          if (!_hasPin) ...[
            TextField(
              key: const Key('pin-field'),
              controller: _pin,
              obscureText: true,
              keyboardType: TextInputType.number,
              maxLength: 8,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'ফোনের লক PIN (শুধু সংখ্যা)',
                border: OutlineInputBorder(),
              ),
            ),
            FilledButton(key: const Key('pin-save'), onPressed: _save, child: const Text('PIN সেভ করুন')),
          ] else ...[
            const Text('✅ PIN সেভ করা আছে।'),
            const SizedBox(height: 8),
            FilledButton(
              key: const Key('test-start'),
              onPressed: _start,
              child: const Text('টেস্ট শুরু (২০ সেকেন্ড পরে)'),
            ),
            OutlinedButton(onPressed: _delete, child: const Text('PIN মুছে ফেলুন')),
          ],
          if (_message != null) ...[
            const SizedBox(height: 12),
            Text(_message!, style: const TextStyle(fontWeight: FontWeight.bold)),
          ],
          const SizedBox(height: 16),
          OutlinedButton(onPressed: _refresh, child: const Text('ফলাফল দেখুন')),
          const SizedBox(height: 8),
          SelectableText(_log, key: const Key('test-log')),
        ],
      ),
    );
  }
}
