package dev.evox.evox_app

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Connects the Flutter app to EvoxAccessibilityService (channel "evox/operator"). */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "evox/operator")
            .setMethodCallHandler { call, result ->
                val svc = EvoxAccessibilityService.instance
                when (call.method) {
                    "isEnabled" -> result.success(svc != null)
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
                            "bringToFront" -> result.success(svc.bringAppToFront())
                            else -> result.notImplemented()
                        }
                    }
                }
            }
    }
}
