package com.example.mushare

import android.content.Intent
import android.content.ContentValues
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream

class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mushare/audio_output")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openOutputSettings" -> {
                        try {
                            // Android decide el encaminamiento de audio. Desde esta pantalla
                            // el usuario puede conectar/elegir su parlante Bluetooth.
                            startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS))
                            result.success(null)
                        } catch (error: Exception) {
                            result.error("OPEN_AUDIO_SETTINGS", error.message, null)
                        }
                    }
                    "openBluetoothSettings" -> {
                        try {
                            startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS))
                            result.success(null)
                        } catch (error: Exception) {
                            result.error("OPEN_BLUETOOTH_SETTINGS", error.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mushare/public_music")
            .setMethodCallHandler { call, result ->
                if (call.method != "publishAudio") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val sourcePath = call.argument<String>("sourcePath")
                val displayName = call.argument<String>("displayName")
                if (sourcePath.isNullOrBlank() || displayName.isNullOrBlank()) {
                    result.error("INVALID_ARGUMENT", "Falta el archivo de audio", null)
                    return@setMethodCallHandler
                }
                try {
                    val values = ContentValues().apply {
                        put(MediaStore.Audio.Media.DISPLAY_NAME, displayName)
                        val mimeType = when (displayName.substringAfterLast('.', "").lowercase()) {
                            "mp3" -> "audio/mpeg"
                            "m4a" -> "audio/mp4"
                            "mp4" -> "audio/mp4"
                            "wav" -> "audio/wav"
                            "ogg" -> "audio/ogg"
                            "flac" -> "audio/flac"
                            else -> "application/octet-stream"
                        }
                        put(MediaStore.Audio.Media.MIME_TYPE, mimeType)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                            put(MediaStore.Audio.Media.RELATIVE_PATH, "${Environment.DIRECTORY_MUSIC}/MuShare")
                            put(MediaStore.Audio.Media.IS_PENDING, 1)
                        }
                    }
                    val uri = contentResolver.insert(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, values)
                        ?: throw IllegalStateException("No se pudo crear el archivo público")
                    try {
                        FileInputStream(File(sourcePath)).use { input ->
                            contentResolver.openOutputStream(uri)?.use { output -> input.copyTo(output) }
                                ?: throw IllegalStateException("No se pudo abrir el archivo público")
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                            values.clear()
                            values.put(MediaStore.Audio.Media.IS_PENDING, 0)
                            contentResolver.update(uri, values, null, null)
                        }
                        result.success(uri.toString())
                    } catch (error: Exception) {
                        contentResolver.delete(uri, null, null)
                        throw error
                    }
                } catch (error: Exception) {
                    result.error("PUBLISH_AUDIO", error.message, null)
                }
            }

    }
}
