import 'package:flutter_foreground_task/flutter_foreground_task.dart';

/// Keeps EVOX alive in the background (a notification is always shown while it listens)
/// and can bring the app to the front when the wake word is heard.
/// Behind an interface so tests use a fake.
abstract class HandsFreeService {
  /// Asks for what Android needs (notifications, no battery saving, show over other apps).
  /// Returns a note for the user when something is still missing, else null.
  /// With [askOverlay] false the "show over other apps" permission is not requested
  /// (EVOX then cannot open itself from the background).
  Future<String?> prepare({bool askOverlay = true});

  /// Starts the background service. Returns a problem text, or null when it runs.
  Future<String?> start();

  Future<void> stop();

  /// Wakes the screen and opens EVOX in front (needs the "show over other apps" permission).
  Future<void> bringToFront();
}

/// The task has nothing to do: it only keeps the app process and the microphone
/// permission alive. The listening itself runs inside the app.
@pragma('vm:entry-point')
void evoxHandsFreeCallback() {
  FlutterForegroundTask.setTaskHandler(_KeepAliveHandler());
}

class _KeepAliveHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}
}

class ForegroundHandsFreeService implements HandsFreeService {
  bool _initialised = false;

  void _init() {
    if (_initialised) return;
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'evox_handsfree',
        channelName: 'EVOX hands-free',
        channelDescription: 'Shown while EVOX listens for the word "Evox".',
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.repeat(60000),
        autoRunOnBoot: false,
        allowWakeLock: true,
        allowWifiLock: false,
      ),
    );
    _initialised = true;
  }

  @override
  Future<String?> prepare({bool askOverlay = true}) async {
    _init();
    String? note;
    try {
      final permission = await FlutterForegroundTask.checkNotificationPermission();
      if (permission != NotificationPermission.granted) {
        await FlutterForegroundTask.requestNotificationPermission();
      }
      if (!await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
        await FlutterForegroundTask.requestIgnoreBatteryOptimization();
      }
      if (askOverlay && !await FlutterForegroundTask.canDrawOverlays) {
        await FlutterForegroundTask.openSystemAlertWindowSettings();
        note =
            'EVOX AI-কে "অন্য অ্যাপের উপরে দেখানো" (Display over other apps) অনুমতি দিন, তাহলে ডাকলে অ্যাপ নিজে সামনে আসবে। অনুমতি দিয়ে ফিরে এসে আবার চালু করুন।';
      }
    } catch (_) {
      // Permission screens are a convenience; starting is tried anyway.
    }
    return note;
  }

  @override
  Future<String?> start() async {
    _init();
    try {
      if (await FlutterForegroundTask.isRunningService) return null;
      await FlutterForegroundTask.startService(
        serviceId: 4242,
        serviceTypes: [ForegroundServiceTypes.microphone],
        notificationTitle: 'EVOX শুনছে',
        notificationText: '"Evox" বলে ডাকুন',
        callback: evoxHandsFreeCallback,
      );
      if (!await FlutterForegroundTask.isRunningService) {
        return 'ব্যাকগ্রাউন্ড সার্ভিস চালু হয়নি। নোটিফিকেশন ও মাইক্রোফোনের অনুমতি দেখুন।';
      }
      return null;
    } catch (_) {
      return 'ব্যাকগ্রাউন্ড সার্ভিস চালু হয়নি।';
    }
  }

  @override
  Future<void> stop() async {
    try {
      await FlutterForegroundTask.stopService();
    } catch (_) {}
  }

  @override
  Future<void> bringToFront() async {
    try {
      if (await FlutterForegroundTask.isAppOnForeground) return;
      FlutterForegroundTask.wakeUpScreen();
      FlutterForegroundTask.launchApp();
    } catch (_) {}
  }
}
