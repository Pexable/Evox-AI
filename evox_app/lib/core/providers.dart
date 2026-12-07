import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/account/data/account_repository_impl.dart';
import '../features/account/domain/account_repository.dart';
import '../features/admin/data/admin_repository_impl.dart';
import '../features/admin/domain/admin_repository.dart';
import '../features/auth/data/auth_repository_impl.dart';
import '../features/auth/domain/auth_repository.dart';
import '../features/chat/data/chat_repository_impl.dart';
import '../features/chat/domain/chat_repository.dart';
import '../features/feedback/data/feedback_repository_impl.dart';
import '../features/feedback/domain/feedback_repository.dart';
import '../features/memory/data/memory_repository_impl.dart';
import '../features/operator/data/operator_repository_impl.dart';
import '../features/operator/domain/operator_repository.dart';
import 'operator/lock_test_platform.dart';
import 'operator/screen_operator.dart';
import '../features/mytools/data/my_tools_repository_impl.dart';
import '../features/mytools/domain/my_tools_repository.dart';
import '../features/memory/domain/memory_repository.dart';
import '../features/voice/data/voice_repository_impl.dart';
import '../features/voice/domain/voice_repository.dart';
import 'agent/agent_runner.dart';
import 'agent/device_services.dart';
import 'agent/tools_repository.dart';
import 'network/api_client.dart';
import 'voice/audio_capture.dart';
import 'voice/speaker.dart';
import 'storage/token_storage.dart';

final tokenStorageProvider = Provider<TokenStorage>((ref) => TokenStorage());

/// Overridden in main() with the saved (or default) server address.
final initialServerUrlProvider = Provider<String>(
  (ref) => throw UnimplementedError('initialServerUrlProvider must be overridden'),
);

final serverUrlProvider = StateProvider<String>(
  (ref) => ref.watch(initialServerUrlProvider),
);

final apiClientProvider = Provider<ApiClient>(
  (ref) => ApiClient(
    serverUrl: ref.watch(serverUrlProvider),
    storage: ref.watch(tokenStorageProvider),
  ),
);

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepositoryImpl(
    ref.watch(apiClientProvider),
    ref.watch(tokenStorageProvider),
  ),
);

final accountRepositoryProvider = Provider<AccountRepository>(
  (ref) => AccountRepositoryImpl(ref.watch(apiClientProvider)),
);

final chatRepositoryProvider = Provider<ChatRepository>(
  (ref) => ChatRepositoryImpl(ref.watch(apiClientProvider)),
);

final adminRepositoryProvider = Provider<AdminRepository>(
  (ref) => AdminRepositoryImpl(ref.watch(apiClientProvider)),
);

final feedbackRepositoryProvider = Provider<FeedbackRepository>(
  (ref) => FeedbackRepositoryImpl(ref.watch(apiClientProvider)),
);

final operatorRepositoryProvider = Provider<OperatorRepository>(
  (ref) => OperatorRepositoryImpl(ref.watch(apiClientProvider)),
);

final lockTestProvider =
    Provider<LockTestPlatform>((ref) => MethodChannelLockTest());

final screenOperatorProvider =
    Provider<ScreenOperator>((ref) => MethodChannelScreenOperator());

final myToolsRepositoryProvider = Provider<MyToolsRepository>(
  (ref) => MyToolsRepositoryImpl(ref.watch(apiClientProvider)),
);

final memoryRepositoryProvider = Provider<MemoryRepository>(
  (ref) => MemoryRepositoryImpl(ref.watch(apiClientProvider)),
);

final voiceRepositoryProvider = Provider<VoiceRepository>(
  (ref) => VoiceRepositoryImpl(ref.watch(apiClientProvider)),
);

/// Created only when the user first taps the microphone.
final audioCaptureProvider = Provider<AudioCapture>((ref) {
  final capture = RecordAudioCapture();
  ref.onDispose(capture.dispose);
  return capture;
});

final speakerProvider = Provider<Speaker>((ref) {
  final speaker = FlutterTtsSpeaker();
  ref.onDispose(speaker.stop);
  return speaker;
});

final urlOpenerProvider = Provider<UrlOpener>((ref) => LaunchUrlOpener());
final contactsServiceProvider =
    Provider<ContactsService>((ref) => FlutterContactsService());
final phoneCallerProvider = Provider<PhoneCaller>((ref) => DirectPhoneCaller());
final toolsRepositoryProvider = Provider<ToolsRepository>(
  (ref) => ToolsRepositoryImpl(ref.watch(apiClientProvider)),
);

final agentRunnerProvider = Provider<AgentRunner>(
  (ref) => AgentRunner(
    opener: ref.watch(urlOpenerProvider),
    contacts: ref.watch(contactsServiceProvider),
    tools: ref.watch(toolsRepositoryProvider),
  ),
);
