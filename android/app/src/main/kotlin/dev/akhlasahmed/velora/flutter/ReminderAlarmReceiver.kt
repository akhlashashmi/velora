package dev.akhlasahmed.velora.flutter

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.os.PowerManager
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat

class ReminderAlarmReceiver : BroadcastReceiver() {
    companion object {
        private const val TAG = "VeloraReminder"
        const val CHANNEL_ID = "velora_reminders_v2"
        const val ACTION_FIRE = "dev.akhlasahmed.velora.action.REMINDER_FIRE"
        const val ACTION_COMPLETE = "dev.akhlasahmed.velora.action.REMINDER_COMPLETE"
        const val ACTION_SNOOZE = "dev.akhlasahmed.velora.action.REMINDER_SNOOZE"
        const val ACTION_TEST_FIRE = "dev.akhlasahmed.velora.action.REMINDER_TEST_FIRE"

        const val EXTRA_REMINDER_ID = "reminder_id"
        const val EXTRA_TITLE = "reminder_title"
        const val EXTRA_NOTES = "reminder_notes"
        const val EXTRA_TRIGGER_MILLIS = "reminder_trigger_millis"
        const val EXTRA_REPEAT_RULE = "reminder_repeat_rule"

        private const val NOTIFICATION_ID_OFFSET = 80_000
        private const val TEST_NOTIFICATION_ID = 89_999
        private const val SNOOZE_MILLIS = 15 * 60 * 1000L
        private const val WAKE_LOCK_TIMEOUT_MS = 10_000L
        private val VIBRATION_PATTERN = longArrayOf(0L, 300L, 180L, 300L)

        fun ensureChannel(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val manager = context.getSystemService(NotificationManager::class.java) ?: return
            if (manager.getNotificationChannel(CHANNEL_ID) != null) return
            val soundUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
            val audioAttrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION_EVENT)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Reminders",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Scheduled reminders created with Velora"
                enableVibration(true)
                vibrationPattern = VIBRATION_PATTERN
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                setSound(soundUri, audioAttrs)
            }
            manager.createNotificationChannel(channel)
            Log.i(TAG, "Created notification channel $CHANNEL_ID with IMPORTANCE_HIGH")
        }

        /**
         * Verifies that Android runtime notification permission, app-level notifications,
         * and the dedicated Reminders notification channel are all enabled.
         */
        fun reminderNotificationsAvailable(context: Context): Boolean {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                val granted = ContextCompat.checkSelfPermission(
                    context,
                    Manifest.permission.POST_NOTIFICATIONS,
                ) == PackageManager.PERMISSION_GRANTED
                if (!granted) return false
            }
            if (!NotificationManagerCompat.from(context).areNotificationsEnabled()) {
                return false
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                ensureChannel(context)
                val manager = context.getSystemService(NotificationManager::class.java)
                val channel = manager?.getNotificationChannel(CHANNEL_ID)
                if (channel != null && channel.importance == NotificationManager.IMPORTANCE_NONE) {
                    return false
                }
            }
            return true
        }

        fun showTestNotification(context: Context, fromAlarm: Boolean = false): Boolean {
            ensureChannel(context)
            if (!reminderNotificationsAvailable(context)) {
                Log.w(TAG, "Test notification skipped: reminder notifications are disabled or denied")
                return false
            }
            val openIntent = Intent(context, MainActivity::class.java).apply {
                setPackage(context.packageName)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
                putExtra(AssistantCoordinator.EXTRA_ROUTE, "/reminders")
            }
            val contentPi = PendingIntent.getActivity(
                context,
                TEST_NOTIFICATION_ID,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            val title = if (fromAlarm) "Velora Background Reminder Works" else "Velora Notifications Ready"
            val body = if (fromAlarm) {
                "Your device delivered this scheduled alarm notification cleanly."
            } else {
                "Reminder notifications are enabled and ready on this device."
            }
            val notification = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_stat_velora)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setCategory(NotificationCompat.CATEGORY_REMINDER)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setDefaults(NotificationCompat.DEFAULT_ALL)
                .setVibrate(VIBRATION_PATTERN)
                .setAutoCancel(true)
                .setContentIntent(contentPi)
                .build()

            return postNotification(context, TEST_NOTIFICATION_ID, notification)
        }

        fun showReminderNotification(context: Context, record: NativeReminderRecord): Boolean {
            ensureChannel(context)
            if (!reminderNotificationsAvailable(context)) {
                Log.w(TAG, "Cannot post reminder #${record.id}: notifications or channel disabled")
                return false
            }

            val openIntent = Intent(context, MainActivity::class.java).apply {
                setPackage(context.packageName)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
                putExtra(AssistantCoordinator.EXTRA_ROUTE, "/reminders")
            }
            val contentPi = PendingIntent.getActivity(
                context,
                NOTIFICATION_ID_OFFSET + record.id,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

            val doneIntent = Intent(context, ReminderAlarmReceiver::class.java).apply {
                setPackage(context.packageName)
                action = ACTION_COMPLETE
                putExtra(EXTRA_REMINDER_ID, record.id)
            }
            val donePi = PendingIntent.getBroadcast(
                context,
                NOTIFICATION_ID_OFFSET + 10_000 + record.id,
                doneIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

            val snoozeIntent = Intent(context, ReminderAlarmReceiver::class.java).apply {
                setPackage(context.packageName)
                action = ACTION_SNOOZE
                putExtra(EXTRA_REMINDER_ID, record.id)
                putExtra(EXTRA_TITLE, record.title)
                putExtra(EXTRA_NOTES, record.notes)
                putExtra(EXTRA_REPEAT_RULE, record.repeatRule)
            }
            val snoozePi = PendingIntent.getBroadcast(
                context,
                NOTIFICATION_ID_OFFSET + 20_000 + record.id,
                snoozeIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

            val bodyText = record.notes.ifBlank { "Scheduled Velora reminder" }
            val notification = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_stat_velora)
                .setContentTitle(record.title)
                .setContentText(bodyText)
                .setStyle(NotificationCompat.BigTextStyle().bigText(bodyText))
                .setCategory(NotificationCompat.CATEGORY_REMINDER)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setDefaults(NotificationCompat.DEFAULT_ALL)
                .setVibrate(VIBRATION_PATTERN)
                .setAutoCancel(true)
                .setContentIntent(contentPi)
                .addAction(0, "Mark done", donePi)
                .addAction(0, "Snooze 15m", snoozePi)
                .build()

            val posted = postNotification(context, NOTIFICATION_ID_OFFSET + record.id, notification)
            Log.i(TAG, "Posted reminder #${record.id} ('${record.title}'): success=$posted")
            return posted
        }

        private fun postNotification(
            context: Context,
            notificationId: Int,
            notification: Notification,
        ): Boolean {
            return try {
                val manager = context.getSystemService(NotificationManager::class.java)
                if (manager != null) {
                    manager.notify(notificationId, notification)
                } else {
                    NotificationManagerCompat.from(context).notify(notificationId, notification)
                }
                true
            } catch (error: SecurityException) {
                Log.e(TAG, "SecurityException posting notification #$notificationId", error)
                false
            } catch (error: Exception) {
                Log.e(TAG, "Unexpected error posting notification #$notificationId", error)
                false
            }
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        Log.i(TAG, "onReceive action=$action")

        if (action == ACTION_TEST_FIRE) {
            val pendingResult = goAsync()
            try {
                showTestNotification(context, fromAlarm = true)
            } finally {
                pendingResult.finish()
            }
            return
        }

        val reminderId = intent.getIntExtra(EXTRA_REMINDER_ID, -1)
        if (reminderId <= 0) {
            Log.w(TAG, "Ignoring reminder broadcast without valid ID")
            return
        }

        val pendingResult = goAsync()
        val pm = context.getSystemService(PowerManager::class.java)
        val wakeLock = try {
            pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "velora:ReminderAlarmWakeLock")?.apply {
                setReferenceCounted(false)
                acquire(WAKE_LOCK_TIMEOUT_MS)
            }
        } catch (_: Exception) {
            null
        }

        try {
            when (action) {
                ACTION_FIRE -> {
                    val stored = ReminderStorage.find(context, reminderId)
                    val title = intent.getStringExtra(EXTRA_TITLE) ?: stored?.title ?: "Reminder"
                    val notes = intent.getStringExtra(EXTRA_NOTES) ?: stored?.notes ?: ""
                    val triggerMillis = intent.getLongExtra(
                        EXTRA_TRIGGER_MILLIS,
                        stored?.triggerAtMillis ?: System.currentTimeMillis(),
                    )
                    val repeatRule = intent.getStringExtra(EXTRA_REPEAT_RULE) ?: stored?.repeatRule ?: "none"
                    val record = NativeReminderRecord(
                        id = reminderId,
                        title = title,
                        notes = notes,
                        triggerAtMillis = triggerMillis,
                        repeatRule = repeatRule,
                    )
                    showReminderNotification(context, record)

                    if (repeatRule == "none") {
                        ReminderStorage.remove(context, reminderId)
                        NativeToolChannel.notifyReminderEvent(context, reminderId, "fired", null)
                    } else {
                        val nextMillis = ExactAlarmScheduler.advanceTriggerMillis(
                            triggerMillis,
                            repeatRule,
                            System.currentTimeMillis(),
                        )
                        ExactAlarmScheduler.schedule(
                            context,
                            record.copy(triggerAtMillis = nextMillis),
                        )
                        NativeToolChannel.notifyReminderEvent(context, reminderId, "rescheduled", nextMillis)
                    }
                }

                ACTION_COMPLETE -> {
                    NotificationManagerCompat.from(context)
                        .cancel(NOTIFICATION_ID_OFFSET + reminderId)
                    ExactAlarmScheduler.cancel(context, reminderId)
                    NativeToolChannel.notifyReminderEvent(context, reminderId, "completed", null)
                }

                ACTION_SNOOZE -> {
                    NotificationManagerCompat.from(context)
                        .cancel(NOTIFICATION_ID_OFFSET + reminderId)
                    val stored = ReminderStorage.find(context, reminderId)
                    val title = intent.getStringExtra(EXTRA_TITLE) ?: stored?.title ?: "Reminder"
                    val notes = intent.getStringExtra(EXTRA_NOTES) ?: stored?.notes ?: ""
                    val repeatRule = intent.getStringExtra(EXTRA_REPEAT_RULE) ?: stored?.repeatRule ?: "none"
                    val snoozeAt = System.currentTimeMillis() + SNOOZE_MILLIS
                    ExactAlarmScheduler.schedule(
                        context,
                        NativeReminderRecord(
                            id = reminderId,
                            title = title,
                            notes = notes,
                            triggerAtMillis = snoozeAt,
                            repeatRule = repeatRule,
                        ),
                    )
                    NativeToolChannel.notifyReminderEvent(context, reminderId, "snoozed", snoozeAt)
                }
            }
        } finally {
            try {
                if (wakeLock?.isHeld == true) wakeLock.release()
            } catch (_: Exception) {
            }
            pendingResult.finish()
        }
    }
}
