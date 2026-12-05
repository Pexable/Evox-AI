import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'handsfree_controller.dart';

/// Settings for hands-free mode: say "Evox" and the microphone starts by itself.
class HandsFreePage extends ConsumerStatefulWidget {
  const HandsFreePage({super.key});

  @override
  ConsumerState<HandsFreePage> createState() => _HandsFreePageState();
}

class _HandsFreePageState extends ConsumerState<HandsFreePage> {
  final _key = TextEditingController();

  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(handsFreeControllerProvider.notifier).load());
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  String _status(HandsFreeState s) {
    switch (s.phase) {
      case HandsFreePhase.off:
        return 'বন্ধ আছে';
      case HandsFreePhase.starting:
        return 'চালু হচ্ছে...';
      case HandsFreePhase.listening:
        return s.usingCustomWord
            ? '"Evox" শোনার জন্য অপেক্ষা করছে'
            : 'টেস্ট শব্দ "Porcupine" শোনার জন্য অপেক্ষা করছে (Evox ফাইল এখনও যোগ হয়নি)';
      case HandsFreePhase.capturing:
        return 'আপনার নির্দেশ শুনছে / কাজ করছে';
    }
  }

  @override
  Widget build(BuildContext context) {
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
          Text('১. Picovoice AccessKey', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          const Text(
            'console.picovoice.ai এ বিনামূল্যে অ্যাকাউন্ট খুলুন। ড্যাশবোর্ডে আপনার AccessKey পাবেন। '
            'সেটা কপি করে নিচে বসান। এটা শুধু আপনার ফোনেই থাকে।',
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('handsfree-key'),
            controller: _key,
            obscureText: true,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: state.hasKey ? 'AccessKey সেভ করা আছে (নতুন দিলে বদলাবে)' : 'AccessKey',
            ),
          ),
          const SizedBox(height: 8),
          Row(children: [
            FilledButton(
              key: const Key('handsfree-save'),
              onPressed: () async {
                await ctl.saveKey(_key.text);
                if (ref.read(handsFreeControllerProvider).hasKey) _key.clear();
              },
              child: const Text('সেভ করুন'),
            ),
            const SizedBox(width: 8),
            if (state.hasKey)
              TextButton(onPressed: ctl.clearKey, child: const Text('Key মুছুন')),
          ]),
          const SizedBox(height: 24),
          Text('২. "Evox" শব্দের ফাইল', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          const Text(
            'Picovoice Console → Porcupine → Language English → শব্দ লিখুন "Evox" → Train → '
            'Platform: Android → Download। যে .ppn ফাইল পাবেন, তার নাম বদলে evox_android.ppn করে '
            'GitHub এ evox_app/assets/wake/ ফোল্ডারে আপলোড করুন, তারপর Build APK চালিয়ে নতুন APK বসান। '
            'ফাইল না দিলে টেস্ট শব্দ "Porcupine" দিয়ে কাজ করবে।',
          ),
          const SizedBox(height: 24),
          Text('৩. জেনে রাখুন', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          const Text(
            '• চালু থাকলে নোটিফিকেশনে "EVOX শুনছে" দেখাবে। স্ক্রিন বন্ধ থাকলেও কাজ করবে।\n'
            '• Recent apps থেকে EVOX সোয়াইপ করে বন্ধ করলে শোনা বন্ধ হবে।\n'
            '• ফোন রিস্টার্ট করলে একবার অ্যাপ খুলে আবার সুইচ চালু করতে হবে।\n'
            '• ব্যাটারি কিছুটা বেশি খরচ হবে।',
          ),
        ],
      ),
    );
  }
}
