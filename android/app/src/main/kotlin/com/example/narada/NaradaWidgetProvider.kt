package com.example.narada

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import kotlin.math.roundToInt

class NaradaWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        val views = buildViews(context)
        for (id in appWidgetIds) {
            appWidgetManager.updateAppWidget(id, views)
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        val action = when (intent.action) {
            ACTION_PREV -> "prev"
            ACTION_PLAY_PAUSE -> "play_pause"
            ACTION_NEXT -> "next"
            ACTION_VOL_DOWN -> "vol_down"
            ACTION_VOL_UP -> "vol_up"
            else -> null
        } ?: return

        NaradaWidgetBridge.dispatchAction(context, action)
    }

    companion object {
        private const val PREFS_NAME = "narada_widget_state"
        private const val KEY_TITLE = "title"
        private const val KEY_ARTIST = "artist"
        private const val KEY_PLAYING = "is_playing"
        private const val KEY_VOLUME = "volume"

        const val ACTION_PREV = "com.example.narada.widget.PREV"
        const val ACTION_PLAY_PAUSE = "com.example.narada.widget.PLAY_PAUSE"
        const val ACTION_NEXT = "com.example.narada.widget.NEXT"
        const val ACTION_VOL_DOWN = "com.example.narada.widget.VOL_DOWN"
        const val ACTION_VOL_UP = "com.example.narada.widget.VOL_UP"

        fun saveStateAndUpdate(
            context: Context,
            title: String,
            artist: String,
            isPlaying: Boolean,
            volume: Double
        ) {
            context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .putString(KEY_TITLE, title)
                .putString(KEY_ARTIST, artist)
                .putBoolean(KEY_PLAYING, isPlaying)
                .putFloat(KEY_VOLUME, volume.toFloat().coerceIn(0f, 1f))
                .apply()
            updateAll(context)
        }

        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, NaradaWidgetProvider::class.java)
            )
            if (ids.isEmpty()) return
            val views = buildViews(context)
            for (id in ids) {
                manager.updateAppWidget(id, views)
            }
        }

        private fun buildViews(context: Context): RemoteViews {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val title = prefs.getString(KEY_TITLE, "")?.takeIf { it.isNotEmpty() } ?: "Narada"
            val artist = prefs.getString(KEY_ARTIST, "") ?: ""
            val isPlaying = prefs.getBoolean(KEY_PLAYING, false)
            val volume = prefs.getFloat(KEY_VOLUME, 1f).coerceIn(0f, 1f)
            val volPercent = (volume * 100f).roundToInt()

            val views = RemoteViews(context.packageName, R.layout.narada_widget)
            views.setTextViewText(R.id.widget_title, title)
            views.setTextViewText(
                R.id.widget_artist,
                if (artist.isNotEmpty()) artist else if (title == "Narada") "Tap to open" else "Unknown artist"
            )
            views.setImageViewResource(
                R.id.widget_play_pause,
                if (isPlaying) R.drawable.ic_widget_pause else R.drawable.ic_widget_play
            )
            views.setTextViewText(R.id.widget_vol_label, "${volPercent}%")

            // Tap header to launch / bring Narada to the foreground.
            val openIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            val openPending = PendingIntent.getActivity(
                context,
                0,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_header, openPending)

            views.setOnClickPendingIntent(R.id.widget_prev, actionPendingIntent(context, ACTION_PREV, 1))
            views.setOnClickPendingIntent(R.id.widget_play_pause, actionPendingIntent(context, ACTION_PLAY_PAUSE, 2))
            views.setOnClickPendingIntent(R.id.widget_next, actionPendingIntent(context, ACTION_NEXT, 3))
            views.setOnClickPendingIntent(R.id.widget_vol_down, actionPendingIntent(context, ACTION_VOL_DOWN, 4))
            views.setOnClickPendingIntent(R.id.widget_vol_up, actionPendingIntent(context, ACTION_VOL_UP, 5))

            return views
        }

        private fun actionPendingIntent(
            context: Context,
            action: String,
            requestCode: Int
        ): PendingIntent {
            val intent = Intent(context, NaradaWidgetProvider::class.java).apply {
                this.action = action
            }
            return PendingIntent.getBroadcast(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }
    }
}
