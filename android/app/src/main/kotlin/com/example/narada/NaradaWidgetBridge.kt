package com.example.narada

import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

object NaradaWidgetBridge {
    private const val CHANNEL = "narada/widget"
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    private var channel: MethodChannel? = null

    @Volatile
    private var pendingAction: String? = null

    fun attach(context: Context, flutterEngine: FlutterEngine) {
        val appContext = context.applicationContext
        val methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        methodChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "updateWidget" -> {
                    val title = call.argument<String>("title") ?: ""
                    val artist = call.argument<String>("artist") ?: ""
                    val isPlaying = call.argument<Boolean>("isPlaying") ?: false
                    val volume = call.argument<Double>("volume") ?: 1.0
                    NaradaWidgetProvider.saveStateAndUpdate(
                        appContext,
                        title = title,
                        artist = artist,
                        isPlaying = isPlaying,
                        volume = volume
                    )
                    result.success(null)
                }
                "consumePendingAction" -> {
                    val action = pendingAction
                    pendingAction = null
                    result.success(action)
                }
                else -> result.notImplemented()
            }
        }
        channel = methodChannel
    }

    fun dispatchAction(context: Context, action: String) {
        val current = channel
        if (current != null) {
            mainHandler.post {
                current.invokeMethod("action", action)
            }
        } else {
            // App process was not running yet; launch MainActivity and replay once Flutter attaches.
            pendingAction = action
            val launchIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            context.startActivity(launchIntent)
        }
    }
}
