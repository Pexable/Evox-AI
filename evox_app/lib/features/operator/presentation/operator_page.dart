import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import 'operator_controller.dart';

/// "EVOX Operator": tell EVOX a goal and it works the phone (Chrome etc.) step by step.
class OperatorPage extends ConsumerStatefulWidget {
  const OperatorPage({super.key});

  @override
  ConsumerState<OperatorPage> createState() => _OperatorPageState();
}

class _OperatorPageState extends ConsumerState<OperatorPage> with WidgetsBindingObserver {
  final _goal = TextEditingController();
  final _answer = TextEditingController();
  bool? _enabled;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkEnabled();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkEnabled();
  }

  Future<void> _checkEnabled() async {
    final on = await ref.read(screenOperatorProvider).isEnabled();
    if (mounted) setState(() => _enabled = on);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _goal.dispose();
    _answer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final op = ref.watch(operatorControllerProvider);
    final ctrl = ref.read(operatorControllerProvider.notifier);
    final idle = op.phase == OperatorPhase.idle;
    final finished = op.phase == OperatorPhase.done ||
        op.phase == OperatorPhase.failed ||
        op.phase == OperatorPhase.stopped;

    return Scaffold(
      appBar: AppBar(title: const Text('EVOX Operator')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_enabled == false) _permissionCard(),
          if (idle || finished) ...[
            TextField(
              key: const Key('operator-goal'),
              controller: _goal,
              minLines: 2,
              maxLines: 4,
              maxLength: 500,
              decoration: const InputDecoration(
                labelText: 'কী করতে হবে?',
                hintText: 'যেমন: Chrome খুলে nbr.gov.bd এ যাও',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              key: const Key('operator-start'),
              onPressed: _enabled == true
                  ? () {
                      ctrl.start(_goal.text);
                    }
                  : null,
              icon: const Icon(Icons.play_arrow),
              label: const Text('শুরু করুন'),
            ),
            const SizedBox(height: 8),
            const Text(
              'নিরাপত্তা: পাসওয়ার্ড, ওটিপি আর ক্যাপচা আপনি নিজে লিখবেন। জমা দেওয়া, পেমেন্ট, পাঠানো বা '
              'মোছার আগে EVOX আপনার অনুমতি চাইবে। চলার সময় থামাতে ভলিউম ডাউন বোতাম চাপুন।',
              style: TextStyle(fontSize: 12),
            ),
          ],
          if (op.busy)
            Card(
              child: ListTile(
                leading: const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                title: Text('কাজ চলছে (ধাপ ${op.step})'),
                subtitle: const Text('থামাতে ভলিউম ডাউন চাপুন বা এখানে Stop চাপুন'),
                trailing: TextButton(
                  key: const Key('operator-stop'),
                  onPressed: ctrl.stop,
                  child: const Text('Stop'),
                ),
              ),
            ),
          if (op.phase == OperatorPhase.needsConfirm)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(op.prompt, style: const TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        FilledButton(
                          key: const Key('operator-yes'),
                          onPressed: () => ctrl.confirm(true),
                          child: const Text('হ্যাঁ, করুন'),
                        ),
                        const SizedBox(width: 12),
                        OutlinedButton(
                          key: const Key('operator-no'),
                          onPressed: () => ctrl.confirm(false),
                          child: const Text('না, থামুন'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          if (op.phase == OperatorPhase.needsUser)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(op.prompt, style: const TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    TextField(
                      key: const Key('operator-answer'),
                      controller: _answer,
                      decoration: const InputDecoration(
                        hintText: 'উত্তর (গোপন তথ্য এখানে লিখবেন না)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        FilledButton(
                          key: const Key('operator-continue'),
                          onPressed: () {
                            final text = _answer.text;
                            _answer.clear();
                            ctrl.resume(answer: text);
                          },
                          child: const Text('চালিয়ে যান'),
                        ),
                        const SizedBox(width: 12),
                        OutlinedButton(onPressed: ctrl.stop, child: const Text('থামুন')),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          if (op.log.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text('কী হচ্ছে', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            for (final line in op.log)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text('• $line'),
              ),
          ],
        ],
      ),
    );
  }

  Widget _permissionCard() {
    return Card(
      key: const Key('operator-permission'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'আগে অনুমতি দিন',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 8),
            const Text(
              'Accessibility সেটিংসে গিয়ে "EVOX Operator" খুঁজে চালু করুন। ফিরে এলে এই পেজ নিজেই বুঝে নেবে।',
            ),
            const SizedBox(height: 8),
            FilledButton(
              key: const Key('operator-open-settings'),
              onPressed: () => ref.read(screenOperatorProvider).openSettings(),
              child: const Text('Accessibility সেটিংস খুলুন'),
            ),
          ],
        ),
      ),
    );
  }
}
