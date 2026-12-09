package dev.akhlasahmed.velora.flutter

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import java.util.Calendar

object ExactAlarmScheduler {
    private const val REQUEST_CODE_OFFSET = 70_000

    fun canScheduleExactAlarms(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        val am = context.getSystemService(AlarmManager::class.java) ?: return false
        return am.canScheduleExactAlarms()
    }

    fun openExactAlarmSettings(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        return try {
            val intent = Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM).apply {
                data = Uri.parse("package:${context.packageName}")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    fun schedule(context: Context, record: NativeReminderRecord): Boolean {
        ReminderStorage.upsert(context, record)
        if (!canScheduleExactAlarms(context)) return false
        val am = context.getSystemService(AlarmManager::class.java) ?: return false
        val pi = buildTriggerPendingIntent(context, record)
        return try {
            am.setExactAndAllowWhileIdle(
                AlarmManager.RTC_WAKEUP,
                record.triggerAtMillis,
                pi,
            )
            true
        } catch (_: SecurityException) {
            false
        }
    }

    fun cancel(context: Context, reminderId: Int) {
        ReminderStorage.remove(context, reminderId)
        val am = context.getSystemService(AlarmManager::class.java) ?: return
        val pi = PendingIntent.getBroadcast(
            context,
            REQUEST_CODE_OFFSET + reminderId,
            Intent(context, ReminderAlarmReceiver::class.java).apply {
                action = ReminderAlarmReceiver.ACTION_FIRE
            },
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
        )
        if (pi != null) {
            am.cancel(pi)
            pi.cancel()
        }
    }

    fun rescheduleAll(context: Context, fireMissed: Boolean) {
        val now = System.currentTimeMillis()
        val records = ReminderStorage.getAll(context)
        for (record in records) {
            if (record.triggerAtMillis > now) {
                schedule(context, record)
            } else if (record.repeatRule != "none") {
                val next = advanceTriggerMillis(record.triggerAtMillis, record.repeatRule, now)
                schedule(context, record.copy(triggerAtMillis = next))
            } else if (fireMissed && canScheduleExactAlarms(context)) {
                ReminderAlarmReceiver.showReminderNotification(context, record)
                ReminderStorage.remove(context, record.id)
            }
        }
    }

    fun advanceTriggerMillis(fromMillis: Long, repeatRule: String, nowMillis: Long): Long {
        val cal = Calendar.getInstance().apply { timeInMillis = fromMillis }
        val stepField = when (repeatRule) {
            "weekly" -> Calendar.WEEK_OF_YEAR
            "daily" -> Calendar.DAY_OF_YEAR
            else -> return fromMillis
        }
        while (cal.timeInMillis <= nowMillis) {
            cal.add(stepField, 1)
        }
        return cal.timeInMillis
    }

    private fun buildTriggerPendingIntent(
        context: Context,
        record: NativeReminderRecord,
    ): PendingIntent {
        val intent = Intent(context, ReminderAlarmReceiver::class.java).apply {
            action = ReminderAlarmReceiver.ACTION_FIRE
            putExtra(ReminderAlarmReceiver.EXTRA_REMINDER_ID, record.id)
            putExtra(ReminderAlarmReceiver.EXTRA_TITLE, record.title)
            putExtra(ReminderAlarmReceiver.EXTRA_NOTES, record.notes)
            putExtra(ReminderAlarmReceiver.EXTRA_TRIGGER_MILLIS, record.triggerAtMillis)
            putExtra(ReminderAlarmReceiver.EXTRA_REPEAT_RULE, record.repeatRule)
        }
        return PendingIntent.getBroadcast(
            context,
            REQUEST_CODE_OFFSET + record.id,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }
}
