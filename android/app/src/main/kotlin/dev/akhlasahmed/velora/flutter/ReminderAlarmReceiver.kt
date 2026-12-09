package dev.akhlasahmed.velora.flutter

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat

class ReminderAlarmReceiver : BroadcastReceiver() {
    companion object {
        const val CHANNEL_ID = "velora_reminders"
        const val ACTION_FIRE = "dev.akhlasahmed.velora.action.REMINDER_FIRE"
        const val ACTION_COMPLETE = "dev.akhlasahmed.velora.action.REMINDER_COMPLETE"
        const val ACTION_SNOOZE = "dev.akhlasahmed.velora.action.REMINDER_SNOOZE"

        const val EXTRA_REMINDER_ID = "reminder_id"
        const val EXTRA_TITLE = "reminder_title"
        const val EXTRA_NOTES = "reminder_notes"
        const val EXTRA_TRIGGER_MILLIS = "reminder_trigger_millis"
        const val EXTRA_REPEAT_RULE = "reminder_repeat_rule"

        private const val NOTIFICATION_ID_OFFSET = 80_000
        private const val SNOOZE_MILLIS = 15 * 60 * 1000L

        fun ensureChannel(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val manager = context.getSystemService(NotificationManager::class.java) ?: return
            if (manager.getNotificationChannel(CHANNEL_ID) != null) return
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Reminders",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Scheduled reminders created with Velora AI"
                enableVibration(true)
            }
            manager.createNotificationChannel(channel)
        }

        fun showReminderNotification(context: Context, record: NativeReminderRecord) {
            ensureChannel(context)
            val openIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
                putExtra(AssistantCoordinator.EXTRA_ROUTE, "/reminders")
            }
            val contentPi = PendingIntent.getActivity(
                context,
                NOTIFICATION_ID_OFFSET + record.id,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

            val doneIntent = Intent(context, ReminderAlarmReceiver::class.java).apply {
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

            val builder = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle(record.title)
                .setContentText(record.notes.ifBlank { "Velora Reminder" })
                .setCategory(NotificationCompat.CATEGORY_REMINDER)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setAutoCancel(true)
                .setContentIntent(contentPi)
                .addAction(0, "Mark done", donePi)
                .addAction(0, "Snooze 15m", snoozePi)

            try {
                NotificationManagerCompat.from(context)
                    .notify(NOTIFICATION_ID_OFFSET + record.id, builder.build())
            } catch (_: SecurityException) {
            }
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val reminderId = intent.getIntExtra(EXTRA_REMINDER_ID, -1)
        if (reminderId <= 0) return

        when (intent.action) {
            ACTION_FIRE -> {
                val title = intent.getStringExtra(EXTRA_TITLE) ?: "Reminder"
                val notes = intent.getStringExtra(EXTRA_NOTES) ?: ""
                val triggerMillis = intent.getLongExtra(
                    EXTRA_TRIGGER_MILLIS,
                    System.currentTimeMillis(),
                )
                val repeatRule = intent.getStringExtra(EXTRA_REPEAT_RULE) ?: "none"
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
                    NativeToolChannel.notifyReminderEvent(reminderId, "fired", null)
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
                    NativeToolChannel.notifyReminderEvent(reminderId, "rescheduled", nextMillis)
                }
            }

            ACTION_COMPLETE -> {
                NotificationManagerCompat.from(context)
                    .cancel(NOTIFICATION_ID_OFFSET + reminderId)
                ExactAlarmScheduler.cancel(context, reminderId)
                NativeToolChannel.notifyReminderEvent(reminderId, "completed", null)
            }

            ACTION_SNOOZE -> {
                NotificationManagerCompat.from(context)
                    .cancel(NOTIFICATION_ID_OFFSET + reminderId)
                val title = intent.getStringExtra(EXTRA_TITLE) ?: "Reminder"
                val notes = intent.getStringExtra(EXTRA_NOTES) ?: ""
                val repeatRule = intent.getStringExtra(EXTRA_REPEAT_RULE) ?: "none"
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
                NativeToolChannel.notifyReminderEvent(reminderId, "snoozed", snoozeAt)
            }
        }
    }
}
