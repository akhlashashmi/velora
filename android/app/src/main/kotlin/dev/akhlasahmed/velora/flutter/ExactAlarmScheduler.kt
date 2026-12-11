package dev.akhlasahmed.velora.flutter

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Log
import java.util.Calendar

object ExactAlarmScheduler {
    private const val TAG = "VeloraReminder"
    private const val REQUEST_CODE_OFFSET = 70_000
    private const val SHOW_INTENT_OFFSET = 75_000
    private const val TEST_ALARM_REQUEST_CODE = 79_999
    private const val MISSED_GRACE_WINDOW_MS = 15 * 60 * 1000L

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
        } catch (error: Exception) {
            Log.w(TAG, "Could not open exact alarm settings", error)
            openAppDetailsSettings(context)
        }
    }

    /**
     * Play-policy-compliant entry point to Android App Info (where users may adjust
     * battery or notification settings if desired) without requesting restricted permissions.
     */
    fun openAppDetailsSettings(context: Context): Boolean {
        return try {
            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.parse("package:${context.packageName}")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
            true
        } catch (error: Exception) {
            Log.w(TAG, "Could not open app details settings", error)
            false
        }
    }

    /**
     * Schedules a reminder with a Play-compliant 2-tier strategy:
     * - Tier 1 (Primary): AlarmManager.setAlarmClock() (with setExactAndAllowWhileIdle() fallback)
     *   when exact alarm permission is granted. Exempt from Android Doze and OEM App Standby.
     * - Tier 2 (Fallback): AlarmManager.setAndAllowWhileIdle() when exact alarms are denied,
     *   ensuring the reminder still fires in the background instead of failing silently.
     *
     * Returns true when exact scheduling succeeded, false when only fallback scheduling was armed.
     */
    fun schedule(context: Context, record: NativeReminderRecord): Boolean {
        ReminderAlarmReceiver.ensureChannel(context)
        val now = System.currentTimeMillis()
        val effectiveTrigger = maxOf(record.triggerAtMillis, now + 1_000L)
        val normalized = record.copy(triggerAtMillis = effectiveTrigger)
        ReminderStorage.upsert(context, normalized)

        val am = context.getSystemService(AlarmManager::class.java) ?: return false
        val pi = buildTriggerPendingIntent(context, normalized)
        val deltaSec = (effectiveTrigger - now) / 1000L

        if (canScheduleExactAlarms(context)) {
            val showPi = buildShowPendingIntent(context, normalized.id)
            try {
                am.setAlarmClock(
                    AlarmManager.AlarmClockInfo(effectiveTrigger, showPi),
                    pi,
                )
                Log.i(TAG, "Armed Tier-1 setAlarmClock for reminder #${normalized.id} in ${deltaSec}s")
                return true
            } catch (error: SecurityException) {
                Log.w(TAG, "setAlarmClock SecurityException for #${normalized.id}", error)
            } catch (error: Exception) {
                Log.w(TAG, "setAlarmClock failed for #${normalized.id}", error)
            }

            try {
                am.setExactAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    effectiveTrigger,
                    pi,
                )
                Log.i(TAG, "Armed Tier-1 setExactAndAllowWhileIdle for reminder #${normalized.id} in ${deltaSec}s")
                return true
            } catch (error: SecurityException) {
                Log.w(TAG, "setExactAndAllowWhileIdle SecurityException for #${normalized.id}", error)
            }
        }

        // Tier 2 fallback: arm an idle-wakeup alarm so the reminder still fires even
        // before the user grants Special App Access for exact alarms.
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                am.setAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    effectiveTrigger,
                    pi,
                )
            } else {
                am.set(AlarmManager.RTC_WAKEUP, effectiveTrigger, pi)
            }
            Log.i(TAG, "Armed Tier-2 inexact fallback for reminder #${normalized.id} in ${deltaSec}s")
        } catch (error: Exception) {
            Log.e(TAG, "Failed to arm fallback alarm for #${normalized.id}", error)
        }
        return false
    }

    /**
     * Arms a short diagnostic alarm (default 10s) so the user can close the app
     * and verify background reminder delivery end-to-end.
     */
    fun scheduleTestAlarm(context: Context, delaySeconds: Int = 10): Boolean {
        ReminderAlarmReceiver.ensureChannel(context)
        val am = context.getSystemService(AlarmManager::class.java) ?: return false
        val triggerAt = System.currentTimeMillis() + (delaySeconds.coerceIn(3, 60) * 1000L)
        val intent = Intent(context, ReminderAlarmReceiver::class.java).apply {
            setPackage(context.packageName)
            action = ReminderAlarmReceiver.ACTION_TEST_FIRE
        }
        val pi = PendingIntent.getBroadcast(
            context,
            TEST_ALARM_REQUEST_CODE,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return try {
            if (canScheduleExactAlarms(context)) {
                val showPi = buildShowPendingIntent(context, 0)
                am.setAlarmClock(AlarmManager.AlarmClockInfo(triggerAt, showPi), pi)
                Log.i(TAG, "Armed exact test alarm in ${delaySeconds}s")
                true
            } else {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pi)
                } else {
                    am.set(AlarmManager.RTC_WAKEUP, triggerAt, pi)
                }
                Log.i(TAG, "Armed inexact test alarm in ${delaySeconds}s")
                true
            }
        } catch (error: Exception) {
            Log.e(TAG, "Failed to arm test alarm", error)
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
                setPackage(context.packageName)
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
                NativeToolChannel.notifyReminderEvent(context, record.id, "rescheduled", next)
            } else if (fireMissed || (now - record.triggerAtMillis) <= MISSED_GRACE_WINDOW_MS) {
                ReminderAlarmReceiver.showReminderNotification(context, record)
                ReminderStorage.remove(context, record.id)
                NativeToolChannel.notifyReminderEvent(context, record.id, "fired", null)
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

    private fun buildShowPendingIntent(context: Context, reminderId: Int): PendingIntent {
        val openIntent = Intent(context, MainActivity::class.java).apply {
            setPackage(context.packageName)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
            putExtra(AssistantCoordinator.EXTRA_ROUTE, "/reminders")
        }
        return PendingIntent.getActivity(
            context,
            SHOW_INTENT_OFFSET + reminderId,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun buildTriggerPendingIntent(
        context: Context,
        record: NativeReminderRecord,
    ): PendingIntent {
        val intent = Intent(context, ReminderAlarmReceiver::class.java).apply {
            setPackage(context.packageName)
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
