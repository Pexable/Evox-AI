import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'handsfree_controller.dart';

/// Hands-free mode: say "Evox" and the microphone starts by itself.
class HandsFreePage extends ConsumerWidget {
  const HandsFreePage({super.key});

  String _status(HandsFreeState s) {
    switch (s.phase) {
      case HandsFreePhase.off:
        return 'বন্ধ আছে';
      case HandsFreePhase.starting:
        return 'চালু হচ্ছে...';
      case HandsFreePhase.listening:
        return '"Evox" শোনার জন্য অপেক্ষা করছে';
      case HandsFreePhase.capturing:
        return 'আপনার নির্দেশ শুনছে / কাজ করছে';
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(handsFreeControllerProvider);
    final ctl = ref.read(handsFreeControllerProvider.notifier);
    return Scaffold(
      appBar: AppBar(title: const Text('হ্যান্ডস-ফ্রি')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: SwitchListTile(
              key: const Key('handsfree-switch'),
              title: const Text('"Evox" বলে ডাকলে শুনবে'),
              subtitle: Text(_status(state)),
              value: state.on,
              onChanged: (v) => v ? ctl.enable() : ctl.disable(),
            ),
          ),
          if (state.error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(state.error!,
                  key: const Key('handsfree-error'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          if (state.note != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(state.note!, key: const Key('handsfree-note')),
            ),
          const SizedBox(height: 16),
          Text('ব্যবহার', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          const Text(
            'সুইচ চালু করুন, যা যা অনুমতি চায় দিন (নোটিফিকেশন, মাইক্রোফোন, অন্য অ্যাপের উপরে দেখানো, '
            'ব্যাটারি Unrestricted)। তারপর "Evox" বা "ইভক্স" বলুন। অ্যাপ সামনে আসবে, নির্দেশ বলুন, '
            'থামলে নিজে থেকে কাজ শুরু হবে।',
          ),
          const SizedBox(height: 16),
          Text('জেনে রাখুন', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          const Text(
            '• ফোনের নিজস্ব স্পিচ রিকগনিশন ব্যবহার হয়: ফ্রি, কিন্তু ইন্টারনেট লাগতে পারে।\n'
            '• কিছু ফোনে প্রতি কয়েক সেকেন্ডে ছোট বিপ শোনা যেতে পারে।\n'
            '• নোটিফিকেশনে "EVOX শুনছে" দেখাবে। স্ক্রিন বন্ধ থাকলেও কাজ করার চেষ্টা করবে।\n'
            '• Recent apps থেকে EVOX সোয়াইপ করে বন্ধ করলে শোনা বন্ধ হবে।\n'
            '• ফোন রিস্টার্ট করলে একবার অ্যাপ খুলে আবার সুইচ চালু করতে হবে।\n'
            '• ব্যাটারি বেশি খরচ হবে।',
          ),
        ],
      ),
    );
  }
}
