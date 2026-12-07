package dev.evox.evox_app

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Connects the Flutter app to EvoxAccessibilityService (channel "evox/operator"). */
class MainActivity : FlutterActivity() {
    /** Only a launch that EVOX itself asked for (evox_wake) may light the screen / show over the lock. */
    private fun applyWake(intent: android.content.Intent?) {
        val wake = intent?.getBooleanExtra("evox_wake", false) ?: false
        if (android.os.Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(wake)
            setTurnScreenOn(wake)
        }
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        applyWake(intent)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: android.content.Intent) {
        applyWake(intent)
        super.onNewIntent(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "evox/operator")
            .setMethodCallHandler { call, result ->
                val svc = EvoxAccessibilityService.instance
                when (call.method) {
                    "isEnabled" -> result.success(svc != null)
                    "hasPin" -> result.success(PinVault.has(this))
                    "savePin" -> {
                        val pin = call.argument<String>("pin") ?: ""
                        if (pin.length in 4..8 && pin.all { it.isDigit() }) {
                            PinVault.save(this, pin)
                            result.success(true)
                        } else {
                            result.success(false)
                        }
                    }
                    "deletePin" -> {
                        PinVault.delete(this)
                        result.success(true)
                    }
                    "moveToBack" -> result.success(moveTaskToBack(true))
                    "openSettings" -> {
                        startActivity(
                            android.content.Intent(android.provider.Settings.ACTION_ACCESSIBILITY_SETTINGS)
                                .addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK),
                        )
                        result.success(true)
                    }
                    else -> {
                        if (svc == null) {
                            result.error("service_off", "Accessibility service is off", null)
                            return@setMethodCallHandler
                        }
                        when (call.method) {
                            "snapshot" -> result.success(svc.snapshot())
                            "click" -> result.success(svc.click(call.argument<Int>("id") ?: -1))
                            "setText" -> result.success(
                                svc.setText(call.argument<Int>("id") ?: -1, call.argument<String>("text") ?: ""),
                            )
                            "scroll" -> result.success(
                                svc.scroll(call.argument<Int>("id") ?: -1, call.argument<Boolean>("down") ?: true),
                            )
                            "back" -> result.success(svc.back())
                            "home" -> result.success(svc.home())
                            "setOperating" -> {
                                svc.operating = call.argument<Boolean>("on") ?: false
                                result.success(true)
                            }
                            "stopRequested" -> result.success(svc.takeStopRequest())
                            "startUnlockTest" -> result.success(
                                svc.startUnlockTest(call.argument<Int>("delay") ?: 20),
                            )
                            "unlockLog" -> result.success(svc.lastUnlockLog)
                            "bringToFront" -> result.success(svc.bringAppToFront())
                            else -> result.notImplemented()
                        }
                    }
                }
            }
    }
}
