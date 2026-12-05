package com.example.swipe_clean

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.ContentUris
import android.net.Uri
import android.provider.MediaStore
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.service.quicksettings.TileService
import android.widget.RemoteViews
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

internal object SystemFeatures {
    private const val PREFS = "swipe_system"
    private const val REMINDER_CHANNEL = "cleanup_reminders"
    private const val REMINDER_ID = 3001
    private val routes = setOf("today_review", "memory_today", "quick_cleanup", "analyze", "candidate_review", "share_review")

    fun routeFrom(intent: Intent?): String? {
        if (intent == null) return null
        // 공유 파일을 읽거나 복사하지 않는다. 앱에서 원본을 다시 선택하는 화면만 표시한다.
        if (intent.action in listOf(Intent.ACTION_SEND, Intent.ACTION_SEND_MULTIPLE) &&
            (intent.type?.startsWith("image/") == true || intent.type?.startsWith("video/") == true)) {
            return "share_review"
        }
        if (intent.action != Intent.ACTION_VIEW) return null
        val uri = intent.data ?: return null
        if (uri.scheme != "swipeclean" || uri.host != "open" ||
            uri.query != null || uri.fragment != null || uri.pathSegments.size != 1) return null
        return uri.pathSegments.first().takeIf { it in routes }
    }

    @Suppress("DEPRECATION")
    fun verifiedSharedIds(context: Context, intent: Intent?): List<String> {
        if (routeFrom(intent) != "share_review" || intent == null) return emptyList()
        return try {
            val uris = if (intent.action == Intent.ACTION_SEND_MULTIPLE)
                intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM).orEmpty()
            else listOfNotNull(intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))
            if (uris.size > 50) return emptyList()
            uris.mapNotNull { uri ->
                val segments = uri.pathSegments
                // 안정적인 external MediaStore URI만 허용한다. FileProvider/클라우드/다른 볼륨은 재선택.
                if (uri.scheme != "content" || uri.authority != MediaStore.AUTHORITY ||
                    uri.query != null || uri.fragment != null || segments.size != 4 ||
                    segments[0] != "external" || segments[2] != "media" ||
                    segments[1] !in listOf("images", "video")) return@mapNotNull null
                val id = segments[3].toLongOrNull()?.takeIf { it > 0 } ?: return@mapNotNull null
                val base = if (segments[1] == "images") MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                    else MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                val canonical = ContentUris.withAppendedId(base, id)
                if (uri != canonical) return@mapNotNull null
                context.contentResolver.query(canonical, arrayOf(MediaStore.MediaColumns._ID), null, null, null)?.use {
                    if (it.moveToFirst() && it.getLong(0) == id) id.toString() else null
                }
            }.distinct().let { ids ->
                // 일부만 일치하면 전체를 재선택하게 하여 공유된 항목이 누락되지 않도록 한다.
                if (ids.size == uris.distinct().size) ids else emptyList()
            }
        } catch (_: Exception) { emptyList() }
    }

    fun launch(context: Context, route: String): Intent =
        Intent(Intent.ACTION_VIEW, android.net.Uri.parse("swipeclean://open/$route"), context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)

    fun pending(context: Context, route: String, request: Int): PendingIntent =
        PendingIntent.getActivity(context, request, launch(context, route),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

    fun snapshot(context: Context, available: Boolean, today: Int, goal: Int, day: String?, updatedAt: Long) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        prefs.edit().apply {
            if (!available || goal !in listOf(10, 20, 50) || today < 0 || day == null) {
                remove("day").remove("today").remove("goal").remove("updatedAt")
            } else {
                putString("day", day).putInt("today", today).putInt("goal", goal).putLong("updatedAt", updatedAt)
            }
        }.apply()
        val manager = AppWidgetManager.getInstance(context)
        updateWidgets(context, manager, manager.getAppWidgetIds(ComponentName(context, CleanupWidget::class.java)))
    }

    fun updateWidgets(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val now = System.currentTimeMillis()
        val currentDay = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date(now))
        val age = now - prefs.getLong("updatedAt", 0)
        val fresh = prefs.getString("day", null) == currentDay && age in 0..(24L * 60 * 60 * 1000)
        val today = prefs.getInt("today", 0)
        val goal = prefs.getInt("goal", 20)
        for (id in ids) {
            val views = RemoteViews(context.packageName, R.layout.cleanup_widget)
            views.setTextViewText(R.id.widget_today, context.getString(R.string.widget_today))
            views.setTextViewText(R.id.widget_memory, context.getString(R.string.widget_memory))
            views.setTextViewText(R.id.widget_progress,
                if (fresh) context.getString(R.string.widget_progress, today, goal) else context.getString(R.string.widget_open))
            views.setOnClickPendingIntent(R.id.widget_today, pending(context, "today_review", 3101))
            views.setOnClickPendingIntent(R.id.widget_memory, pending(context, "memory_today", 3102))
            manager.updateAppWidget(id, views)
        }
    }

    fun canNotify(context: Context): Boolean {
        if (Build.VERSION.SDK_INT >= 33 &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return false
        val manager = context.getSystemService(NotificationManager::class.java)
        return Build.VERSION.SDK_INT < 24 || manager.areNotificationsEnabled()
    }

    private fun alarmIntent(context: Context): PendingIntent =
        PendingIntent.getBroadcast(context, REMINDER_ID, Intent(context, CleanupReminderReceiver::class.java)
            .setAction("com.example.swipe_clean.DAILY_REMINDER"), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

    fun scheduleReminder(context: Context, enabled: Boolean, hour: Int, minute: Int, weekdays: Int = 127): Boolean {
        if (enabled && (!canNotify(context) || hour !in 0..23 || minute !in 0..59 || weekdays !in 1..127)) return false
        val alarm = context.getSystemService(AlarmManager::class.java)
        val pending = alarmIntent(context)
        alarm.cancel(pending)
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        prefs.edit().putBoolean("reminderEnabled", enabled).putInt("hour", hour).putInt("minute", minute).putInt("weekdays", weekdays).apply()
        if (!enabled) {
            context.getSystemService(NotificationManager::class.java).cancel(REMINDER_ID)
            return true
        }
        val next = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, hour); set(Calendar.MINUTE, minute)
            set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
            if (timeInMillis <= System.currentTimeMillis()) add(Calendar.DATE, 1)
            while ((weekdays and (1 shl ((get(Calendar.DAY_OF_WEEK) + 5) % 7))) == 0) add(Calendar.DATE, 1)
        }
        // 정각을 보장하지 않는 알림만 사용한다. 정확한 알람 권한을 요구하지 않는다.
        alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next.timeInMillis, pending)
        return true
    }

    fun analysisProgress(context: Context, running: Boolean, processed: Int = 0, total: Int = 0) {
        val manager = context.getSystemService(NotificationManager::class.java)
        val channel = "cleanup_progress"
        if (!running || total <= 0 || !canNotify(context)) {
            manager.cancel(3002)
            return
        }
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(channel, context.getString(R.string.widget_analysis), NotificationManager.IMPORTANCE_LOW))
        }
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, channel) else Notification.Builder(context)
        val current = processed.coerceIn(0, total)
        manager.notify(3002, builder.setSmallIcon(android.R.drawable.ic_menu_gallery)
            .setContentTitle(context.getString(R.string.widget_analysis))
            .setContentText("$current / $total").setProgress(total, current, false)
            .setContentIntent(pending(context, "analyze", 3105)).setOnlyAlertOnce(true)
            .setOngoing(true).setVisibility(Notification.VISIBILITY_PRIVATE).build())
    }

    fun restoreReminder(context: Context, notify: Boolean) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!prefs.getBoolean("reminderEnabled", false) || !canNotify(context)) return
        val weekdays = prefs.getInt("weekdays", 127).coerceIn(1, 127)
        val today = (Calendar.getInstance().get(Calendar.DAY_OF_WEEK) + 5) % 7
        if (notify && (weekdays and (1 shl today)) != 0) {
            val manager = context.getSystemService(NotificationManager::class.java)
            if (Build.VERSION.SDK_INT >= 26) {
                manager.createNotificationChannel(NotificationChannel(REMINDER_CHANNEL, context.getString(R.string.reminder_channel), NotificationManager.IMPORTANCE_LOW))
            }
            if (Build.VERSION.SDK_INT < 26 || manager.getNotificationChannel(REMINDER_CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE) {
                val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, REMINDER_CHANNEL) else Notification.Builder(context)
                manager.notify(REMINDER_ID, builder.setSmallIcon(android.R.drawable.ic_menu_gallery)
                    .setContentTitle(context.getString(R.string.app_name)).setContentText(context.getString(R.string.reminder_text))
                    .setContentIntent(pending(context, "today_review", 3103)).setAutoCancel(true)
                    .setVisibility(Notification.VISIBILITY_PRIVATE).build())
            }
        }
        scheduleReminder(context, true, prefs.getInt("hour", 19), prefs.getInt("minute", 0), weekdays)
    }
}

class CleanupWidget : AppWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        // 기기 언어 변경 시 기존 RemoteViews도 새 문구로 갱신한다.
        if (intent.action == Intent.ACTION_LOCALE_CHANGED) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, CleanupWidget::class.java))
            SystemFeatures.updateWidgets(context, manager, ids)
        }
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        SystemFeatures.updateWidgets(context, manager, ids)
    }
}

class CleanupTile : TileService() {
    override fun onStartListening() {
        super.onStartListening()
        qsTile?.let { tile ->
            tile.label = getString(R.string.widget_today)
            tile.updateTile()
        }
    }

    override fun onClick() {
        super.onClick()
        // API 34부터 PendingIntent 방식으로만 타일에서 화면을 연다.
        val action = {
            if (Build.VERSION.SDK_INT >= 34) {
                startActivityAndCollapse(SystemFeatures.pending(this, "today_review", 3104))
            } else {
                @Suppress("DEPRECATION")
                startActivityAndCollapse(SystemFeatures.launch(this, "today_review"))
            }
        }
        if (isLocked) unlockAndRun { action() } else action()
    }
}

class CleanupReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        SystemFeatures.restoreReminder(context, intent.action == "com.example.swipe_clean.DAILY_REMINDER")
    }
}
