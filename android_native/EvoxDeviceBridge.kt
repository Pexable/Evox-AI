package com.evox.ai.nativebridge

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.provider.MediaStore
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class EvoxDeviceBridge(private val activity: Activity) {
    private val channelName = "com.evox.ai/device_bridge"
    private val permissionRequestCode = 7001

    fun register(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "checkPermission" -> {
                        val perm = call.argument<String>("permission") ?: ""
                        result.success(hasPermission(perm))
                    }
                    "requestPermissions" -> {
                        val perms = call.argument<List<String>>("permissions") ?: emptyList()
                        val androidPerms = perms.mapNotNull { mapToAndroidPermission(it) }.toTypedArray()
                        if (androidPerms.isNotEmpty()) {
                            ActivityCompat.requestPermissions(activity, androidPerms, permissionRequestCode)
                        }
                        result.success(true)
                    }
                    "handleVoiceCommand" -> {
                        val phrase = (call.argument<String>("phrase") ?: "").trim()
                        if (isCameraOnCommand(phrase)) {
                            if (hasPermission("CAMERA")) {
                                openCameraIntent()
                                result.success(mapOf("triggered" to true, "action" to "CAMERA_OPENED"))
                            } else {
                                ActivityCompat.requestPermissions(
                                    activity,
                                    arrayOf(Manifest.permission.CAMERA),
                                    permissionRequestCode
                                )
                                result.success(mapOf("triggered" to false, "reason" to "CAMERA_PERMISSION_REQUESTED"))
                            }
                        } else {
                            result.success(mapOf("triggered" to false, "reason" to "UNMATCHED_COMMAND"))
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun isCameraOnCommand(phrase: String): Boolean {
        val lower = phrase.lowercase()
        return phrase.contains("ক্যামেরা অন") || lower.contains("camera on") || lower.contains("open camera")
    }

    private fun mapToAndroidPermission(logicalName: String): String? = when (logicalName.uppercase()) {
        "CAMERA" -> Manifest.permission.CAMERA
        "MICROPHONE", "AUDIO" -> Manifest.permission.RECORD_AUDIO
        "LOCATION" -> Manifest.permission.ACCESS_FINE_LOCATION
        "CONTACTS" -> Manifest.permission.READ_CONTACTS
        "CALENDAR" -> Manifest.permission.READ_CALENDAR
        else -> null
    }

    private fun hasPermission(logicalName: String): Boolean {
        val perm = mapToAndroidPermission(logicalName) ?: return false
        return ContextCompat.checkSelfPermission(activity as Context, perm) == PackageManager.PERMISSION_GRANTED
    }

    private fun openCameraIntent() {
        val intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE)
        if (intent.resolveActivity(activity.packageManager) != null) {
            activity.startActivity(intent)
        }
    }
}
