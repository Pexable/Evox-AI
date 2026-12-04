import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/agent/agent_actions.dart';
import '../../../core/agent/agent_runner.dart';
import '../../../core/agent/contact_match.dart';
import '../../../core/error/app_exception.dart';
import '../../../core/providers.dart';
import '../../account/domain/account_models.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/chat_models.dart';

class ChatState {
  const ChatState({
    this.messages = const [],
    this.conversationId,
    this.sending = false,
    this.error,
    this.usage,
    this.pendingCall,
    this.notice,
  });

  final List<ChatMessage> messages;
  final int? conversationId;
  final bool sending;
  final String? error;
  final UsageInfo? usage;

  /// A call that waits for the user's confirmation.
  final PendingCall? pendingCall;

  /// A short message about the last phone action (shown once).
  final String? notice;
}

class ChatController extends Notifier<ChatState> {
  @override
  ChatState build() {
    // A different signed-in user always starts with an empty chat.
    ref.watch(authControllerProvider.select((s) => s.user?.id));
    return const ChatState();
  }

  /// Returns true when the AI answered. On failure the typed message is
  /// removed from the list again, so the page can put it back in the input.
  Future<bool> send(String text) async {
    final message = text.trim();
    if (message.isEmpty || state.sending) return false;

    final before = state.messages;
    final conversationId = state.conversationId;
    state = ChatState(
      messages: [...before, ChatMessage(role: 'user', content: message)],
      conversationId: conversationId,
      sending: true,
      usage: state.usage,
    );

    try {
      final reply = await ref
          .read(chatRepositoryProvider)
          .send(message, conversationId: conversationId);
      final parsed = AgentActions.parse(reply.reply);
      state = ChatState(
        messages: [
          ...state.messages,
          ChatMessage(
            role: 'assistant',
            content: parsed.text.isEmpty ? 'ঠিক আছে।' : parsed.text,
          ),
        ],
        conversationId: reply.conversationId,
        usage: reply.usage,
      );
      if (parsed.actions.isNotEmpty) {
        await _runActions(parsed.actions);
      }
      return true;
    } on AppException catch (e) {
      state = ChatState(
        messages: before,
        conversationId: conversationId,
        error: e.message,
        usage: state.usage,
      );
      if (e.isAuthProblem) {
        await ref.read(authControllerProvider.notifier).sessionEnded(e.message);
      }
      return false;
    }
  }

  /// Carries out what the AI asked for. A call never starts here: it becomes
  /// [ChatState.pendingCall] and waits for the user.
  Future<void> _runActions(List<AgentAction> actions) async {
    final runner = ref.read(agentRunnerProvider);
    String? notice;
    PendingCall? pending;
    for (final action in actions) {
      final outcome = await runner.perform(action);
      notice ??= outcome.note;
      pending ??= outcome.pending;
    }
    state = ChatState(
      messages: state.messages,
      conversationId: state.conversationId,
      usage: state.usage,
      pendingCall: pending,
      notice: notice,
    );
  }

  /// The user said "yes" to one number.
  Future<void> confirmCall(CallOption option) async {
    final pending = state.pendingCall;
    if (pending == null) return;
    state = ChatState(
      messages: state.messages,
      conversationId: state.conversationId,
      usage: state.usage,
    );
    final ok = await ref.read(phoneCallerProvider).call(option.number);
    if (ok) _learnName(pending, option);
    state = ChatState(
      messages: state.messages,
      conversationId: state.conversationId,
      usage: state.usage,
      notice: ok ? null : 'কল শুরু করা যায়নি।',
    );
  }

  /// The user picked a contact whose name is written differently from what
  /// was said. Remember that link (never the phone number) so next time the
  /// AI already knows. Only when memory learning is on; failures are ignored.
  Future<void> _learnName(PendingCall pending, CallOption option) async {
    try {
      final spoken = pending.query.split(RegExp(r'[/|,]')).first.trim();
      if (spoken.isEmpty || option.name == option.number) return;
      if (sameName(spoken, option.name)) return;
      // Learn only when the user really chose between different people.
      // A single guess that was just tapped may be wrong: do not remember it.
      final people = pending.options.map((o) => o.name).toSet();
      if (people.length < 2) return;
      final repo = ref.read(memoryRepositoryProvider);
      if (!await repo.learningEnabled()) return;
      await repo.add(
        category: 'note',
        title: 'নাম চেনা: $spoken',
        content:
            'When I say "$spoken" I mean my contact "${option.name}".',
      );
    } catch (_) {
      // Learning is a bonus: duplicates, limits or network errors are fine.
    }
  }

  void cancelCall() {
    if (state.pendingCall == null) return;
    state = ChatState(
      messages: state.messages,
      conversationId: state.conversationId,
      usage: state.usage,
      notice: 'কল বাতিল করেছি।',
    );
  }

  /// Loads an old conversation from the server so the user can continue it.
  Future<void> openConversation(int id) async {
    if (state.sending) return;
    try {
      final loaded = await ref.read(chatRepositoryProvider).messages(id);
      final messages = loaded
          .map(
            (m) => ChatMessage(
              role: m.role,
              content: AgentActions.strip(m.content),
            ),
          )
          .toList();
      state = ChatState(
        messages: messages,
        conversationId: id,
        usage: state.usage,
      );
    } on AppException catch (e) {
      state = ChatState(
        messages: state.messages,
        conversationId: state.conversationId,
        error: e.message,
        usage: state.usage,
      );
      if (e.isAuthProblem) {
        await ref.read(authControllerProvider.notifier).sessionEnded(e.message);
      }
    }
  }

  /// Call after a conversation was deleted on the server.
  void conversationDeleted(int id) {
    if (state.conversationId == id) newChat();
  }

  void newChat() {
    if (state.sending) return;
    state = ChatState(usage: state.usage);
  }
}

final chatControllerProvider =
    NotifierProvider<ChatController, ChatState>(ChatController.new);
