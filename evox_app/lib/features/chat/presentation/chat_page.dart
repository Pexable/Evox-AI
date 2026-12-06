import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/agent/agent_runner.dart';
import '../../../core/agent/contact_match.dart';
import '../../../core/config/app_config.dart';
import '../../../core/error/app_exception.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../feedback/domain/feedback_repository.dart';
import '../../operator/presentation/operator_controller.dart';
import '../../operator/presentation/operator_page.dart';
import '../../voice/presentation/voice_controller.dart';
import '../domain/chat_models.dart';
import 'chat_controller.dart';
import 'history_page.dart';

class ChatPage extends ConsumerStatefulWidget {
  const ChatPage({super.key});

  /// How many chat screens are open right now (the hands-free listener checks this).
  static int openCount = 0;
  static bool get isOpen => openCount > 0;

  @override
  ConsumerState<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends ConsumerState<ChatPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  late final VoiceController _voiceCtl;

  @override
  void initState() {
    super.initState();
    _voiceCtl = ref.read(voiceControllerProvider.notifier);
    ChatPage.openCount++;
  }

  @override
  void dispose() {
    ChatPage.openCount--;
    // Leaving the chat stops any recording or reading. Done after this frame,
    // because a provider must not change while the widget tree is closing.
    final voice = _voiceCtl;
    Future.microtask(() {
      voice.cancel();
      voice.stopSpeaking();
    });
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _send() async {
    final text = _input.text;
    if (text.trim().isEmpty) return;
    _input.clear();
    _scrollToBottom();
    final ok = await ref.read(chatControllerProvider.notifier).send(text);
    if (!ok && mounted && _input.text.isEmpty) {
      _input.text = text; // give the text back so nothing is lost
    }
    _scrollToBottom();
    if (ok && mounted && ref.read(voiceControllerProvider).speakReplies) {
      final messages = ref.read(chatControllerProvider).messages;
      if (messages.isNotEmpty && !messages.last.isUser) {
        await ref.read(voiceControllerProvider.notifier).speak(messages.last.content);
      }
    }
  }

  /// 👍 / 👎 on an answer. A 👎 asks what the right answer would have been (optional).
  Future<void> _rate(ChatMessage message, int rating) async {
    String? correction;
    if (rating < 0) {
      correction = await showDialog<String>(
        context: context,
        builder: (_) => const _CorrectionDialog(),
      );
      if (correction == null || !mounted) return; // cancelled
    }
    final messenger = ScaffoldMessenger.of(context);
    try {
      final result = await ref
          .read(chatControllerProvider.notifier)
          .rate(message.id!, rating, correction: correction);
      messenger.showSnackBar(SnackBar(content: Text(_feedbackNote(result, correction))));
    } on AppException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  String _feedbackNote(FeedbackResult result, String? correction) {
    if (result.lessonSaved) {
      return 'শিখে রাখলাম। Memory পেজে দেখতে বা মুছতে পারবেন।';
    }
    switch (result.reason) {
      case 'learning_off':
        return 'শেখা বন্ধ আছে, তাই শুধু রেটিং রাখলাম।';
      case 'sensitive':
        return 'এটা গোপন তথ্যের মতো মনে হচ্ছে, তাই মনে রাখিনি।';
      case 'memory_full':
        return 'মেমরি ভর্তি। Memory পেজ থেকে কিছু মুছে দিন।';
      case 'duplicate':
        return 'এমন কিছু আগেই শেখানো আছে।';
    }
    return result.rating > 0 ? 'ধন্যবাদ!' : 'রেটিং রাখলাম।';
  }

  /// "Yes" opens the Operator screen and starts the task; "No" drops it.
  void _startOperation(bool accepted) {
    final goal = ref.read(chatControllerProvider.notifier).takeOperation(accepted: accepted);
    if (goal == null) return;
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const OperatorPage()));
    ref.read(operatorControllerProvider.notifier).start(goal);
  }

  String _clock(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final chat = ref.watch(chatControllerProvider);
    final voice = ref.watch(voiceControllerProvider);
    final theme = Theme.of(context);

    // A finished voice recording: put the words in the box and send them.
    ref.listen(voiceControllerProvider, (previous, next) {
      final text = next.transcript;
      if (text != null && text.isNotEmpty) {
        ref.read(voiceControllerProvider.notifier).consumeTranscript();
        _input.text = text;
        _send();
      }
      final problem = next.error;
      if (problem != null && problem != previous?.error) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(problem)));
        ref.read(voiceControllerProvider.notifier).clearError();
      }
    });

    // A short message about the last phone action (what failed or what was opened).
    ref.listen(chatControllerProvider, (previous, next) {
      final note = next.notice;
      if (note != null && note != previous?.notice) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(note)));
      }
    });

    // If the session ends (e.g. suspended), go back to the sign-in screen.
    ref.listen(authControllerProvider, (previous, next) {
      if (next.status != AuthStatus.authenticated) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: const Text('${AppConfig.appName} Chat'),
        actions: [
          if (voice.speaking)
            IconButton(
              tooltip: 'Stop reading',
              icon: const Icon(Icons.stop_circle_outlined),
              onPressed: () =>
                  ref.read(voiceControllerProvider.notifier).stopSpeaking(),
            ),
          IconButton(
            tooltip: voice.speakReplies
                ? 'Read answers aloud: on'
                : 'Read answers aloud: off',
            icon: Icon(
              voice.speakReplies ? Icons.volume_up : Icons.volume_off_outlined,
            ),
            onPressed: () => ref
                .read(voiceControllerProvider.notifier)
                .setSpeakReplies(!voice.speakReplies),
          ),
          IconButton(
            tooltip: 'History',
            icon: const Icon(Icons.history),
            onPressed: chat.sending
                ? null
                : () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const HistoryPage(),
                      ),
                    );
                    _scrollToBottom();
                  },
          ),
          IconButton(
            tooltip: 'New chat',
            icon: const Icon(Icons.add_comment_outlined),
            onPressed: chat.sending
                ? null
                : () => ref.read(chatControllerProvider.notifier).newChat(),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: chat.messages.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Ask me anything, in Bangla or English.\n${AppConfig.tagline}',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.all(12),
                    itemCount: chat.messages.length,
                    itemBuilder: (context, index) {
                      final message = chat.messages[index];
                      return _Bubble(
                        message: message,
                        onRate: message.id == null || message.isUser
                            ? null
                            : (rating) => _rate(message, rating),
                      );
                    },
                  ),
          ),
          if (chat.sending) ...[
            const LinearProgressIndicator(),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: Text('EVOX is thinking...'),
            ),
          ],
          if (chat.error != null)
            Container(
              width: double.infinity,
              color: theme.colorScheme.errorContainer,
              padding: const EdgeInsets.all(12),
              child: Text(
                chat.error!,
                style: TextStyle(color: theme.colorScheme.onErrorContainer),
              ),
            ),
          if (chat.pendingOperation != null)
            _OperationConfirm(
              goal: chat.pendingOperation!,
              onYes: () => _startOperation(true),
              onNo: () => _startOperation(false),
            ),
          if (chat.pendingCall != null)
            _CallConfirm(
              pending: chat.pendingCall!,
              onPick: (option) =>
                  ref.read(chatControllerProvider.notifier).confirmCall(option),
              onCancel: () =>
                  ref.read(chatControllerProvider.notifier).cancelCall(),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              child: voice.phase == VoicePhase.idle
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _input,
                            minLines: 1,
                            maxLines: 5,
                            keyboardType: TextInputType.multiline,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: const InputDecoration(
                              hintText: 'Type a message',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          tooltip: 'Voice',
                          onPressed: chat.sending
                              ? null
                              : () => ref
                                  .read(voiceControllerProvider.notifier)
                                  .start(),
                          icon: const Icon(Icons.mic),
                        ),
                        IconButton.filled(
                          tooltip: 'Send',
                          onPressed: chat.sending ? null : _send,
                          icon: const Icon(Icons.send),
                        ),
                      ],
                    )
                  : voice.phase == VoicePhase.recording
                      ? Row(
                          children: [
                            IconButton(
                              tooltip: 'Cancel recording',
                              onPressed: () => ref
                                  .read(voiceControllerProvider.notifier)
                                  .cancel(),
                              icon: const Icon(Icons.close),
                            ),
                            Icon(Icons.fiber_manual_record,
                                color: theme.colorScheme.error, size: 16),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'শুনছি... বলুন  ${_clock(voice.seconds)}',
                                style: theme.textTheme.titleMedium,
                              ),
                            ),
                            FilledButton.icon(
                              onPressed: () => ref
                                  .read(voiceControllerProvider.notifier)
                                  .finish(),
                              icon: const Icon(Icons.stop),
                              label: const Text('Stop and send'),
                            ),
                          ],
                        )
                      : const Row(
                          children: [
                            SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            SizedBox(width: 12),
                            Text('আপনার কথা বুঝে নিচ্ছি...'),
                          ],
                        ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Call this person?" - nothing is dialed until one of the buttons is pressed.
class _CallConfirm extends StatelessWidget {
  const _CallConfirm({
    required this.pending,
    required this.onPick,
    required this.onCancel,
  });

  final PendingCall pending;
  final void Function(CallOption option) onPick;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      color: theme.colorScheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              pending.options.length == 1
                  ? 'এই নম্বরে কল করব?'
                  : 'কাকে কল করব? একটা বেছে নিন',
              style: theme.textTheme.titleMedium,
            ),
            if (pending.options.any((o) => o.name != o.number))
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  'খুঁজেছি: ${pending.query}',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            const SizedBox(height: 8),
            for (final option in pending.options)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => onPick(option),
                    icon: const Icon(Icons.call),
                    label: Text(
                      option.name == option.number
                          ? option.number
                          : '${option.name}  •  ${option.number}',
                    ),
                  ),
                ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: onCancel, child: const Text('না, বাতিল')),
            ),
          ],
        ),
      ),
    );
  }
}

class _OperationConfirm extends StatelessWidget {
  const _OperationConfirm({required this.goal, required this.onYes, required this.onNo});

  final String goal;
  final VoidCallback onYes;
  final VoidCallback onNo;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const Key('operation-confirm'),
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'EVOX Operator দিয়ে ফোনে এই কাজ করব?',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(goal),
            const SizedBox(height: 8),
            Row(
              children: [
                FilledButton(
                  key: const Key('operation-yes'),
                  onPressed: onYes,
                  child: const Text('হ্যাঁ, শুরু করুন'),
                ),
                const SizedBox(width: 12),
                OutlinedButton(
                  key: const Key('operation-no'),
                  onPressed: onNo,
                  child: const Text('না'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CorrectionDialog extends StatefulWidget {
  const _CorrectionDialog();

  @override
  State<_CorrectionDialog> createState() => _CorrectionDialogState();
}

class _CorrectionDialogState extends State<_CorrectionDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('উত্তরটা কেমন হওয়া উচিত ছিল?'),
      content: TextField(
        key: const Key('correction-field'),
        controller: _text,
        minLines: 2,
        maxLines: 5,
        maxLength: 500,
        decoration: const InputDecoration(
          hintText: 'যেমন: ছোট করে বলো / ইংরেজি শব্দের বাংলা অর্থ আগে দাও\n(না লিখলেও চলবে)',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('বাদ দিন'),
        ),
        FilledButton(
          key: const Key('correction-send'),
          onPressed: () => Navigator.of(context).pop(_text.text),
          child: const Text('জমা দিন'),
        ),
      ],
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, this.onRate});

  final ChatMessage message;

  /// Shown only for EVOX's saved answers: 1 = 👍, -1 = 👎.
  final void Function(int rating)? onRate;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isUser = message.isUser;
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints:
            BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.85),
        decoration: BoxDecoration(
          color: isUser ? scheme.primaryContainer : scheme.secondaryContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            SelectableText(message.content),
            if (onRate != null)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    key: Key('thumb-up-${message.id}'),
                    tooltip: 'ভালো উত্তর',
                    visualDensity: VisualDensity.compact,
                    iconSize: 18,
                    onPressed: () => onRate!(1),
                    icon: Icon(
                      message.rating == 1 ? Icons.thumb_up : Icons.thumb_up_outlined,
                    ),
                  ),
                  IconButton(
                    key: Key('thumb-down-${message.id}'),
                    tooltip: 'ভুল / ভালো হয়নি',
                    visualDensity: VisualDensity.compact,
                    iconSize: 18,
                    onPressed: () => onRate!(-1),
                    icon: Icon(
                      message.rating == -1 ? Icons.thumb_down : Icons.thumb_down_outlined,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
