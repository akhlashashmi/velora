package dev.akhlasahmed.velora.flutter

import android.app.Activity
import android.app.KeyguardManager
import android.app.PendingIntent
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.provider.AlarmClock
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import java.util.Locale

object SystemAlarmBridge {
    private const val FALLBACK_NOTIFICATION_BASE = 90_000

    fun isClockAppAvailable(context: Context): Boolean {
        val intent = Intent(AlarmClock.ACTION_SET_ALARM)
        return intent.resolveActivity(context.packageManager) != null
    }

    fun setSystemAlarm(
        context: Context,
        activity: Activity?,
        hour: Int,
        minute: Int,
        label: String?,
        days: List<Int>?,
        skipUi: Boolean,
    ): Map<String, Any> {
        val intent = Intent(AlarmClock.ACTION_SET_ALARM).apply {
            putExtra(AlarmClock.EXTRA_HOUR, hour)
            putExtra(AlarmClock.EXTRA_MINUTES, minute)
            if (!label.isNullOrBlank()) {
                putExtra(AlarmClock.EXTRA_MESSAGE, label)
            }
            if (!days.isNullOrEmpty()) {
                putIntegerArrayListExtra(AlarmClock.EXTRA_DAYS, ArrayList(days))
            }
            putExtra(AlarmClock.EXTRA_SKIP_UI, skipUi)
        }

        if (intent.resolveActivity(context.packageManager) == null) {
            return mapOf(
                "ok" to false,
                "errorCode" to "NO_CLOCK_APP",
                "message" to "No compatible system Clock app was found on this device.",
            )
        }

        val formattedTime = String.format(Locale.US, "%02d:%02d", hour, minute)
        val keyguard = context.getSystemService(KeyguardManager::class.java)
        val isLocked = keyguard?.isKeyguardLocked == true

        val successMsg = if (skipUi) {
            if (!label.isNullOrBlank()) {
                "Set system Clock alarm for $formattedTime ($label)."
            } else {
                "Set system Clock alarm for $formattedTime."
            }
        } else {
            "Opened your device Clock app for $formattedTime."
        }

        if (activity != null && !isLocked) {
            try {
                activity.startActivity(intent)
                return mapOf(
                    "ok" to true,
                    "launchedClockUi" to !skipUi,
                    "fallbackNotificationPosted" to false,
                    "message" to successMsg,
                )
            } catch (_: SecurityException) {
            } catch (_: ActivityNotFoundException) {
                return mapOf(
                    "ok" to false,
                    "errorCode" to "NO_CLOCK_APP",
                    "message" to "No compatible system Clock app could handle this request.",
                )
            }
        }

        // Background overlay or locked screen: post a 1-tap confirmation notification
        // instead of failing silently under Android 10+ BAL restrictions.
        if (!isLocked) {
            try {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                context.startActivity(intent)
                return mapOf(
                    "ok" to true,
                    "launchedClockUi" to !skipUi,
                    "fallbackNotificationPosted" to false,
                    "message" to successMsg,
                )
            } catch (_: Exception) {
            }
        }

        return postClockFallbackNotification(context, intent, formattedTime, label, isLocked)
    }

    fun openSystemAlarms(
        context: Context,
        activity: Activity?,
    ): Map<String, Any> {
        val intent = Intent(AlarmClock.ACTION_SHOW_ALARMS)
        if (intent.resolveActivity(context.packageManager) == null) {
            return mapOf(
                "ok" to false,
                "errorCode" to "NO_CLOCK_APP",
                "message" to "No compatible system Clock app was found on this device.",
            )
        }
        return try {
            if (activity != null) {
                activity.startActivity(intent)
            } else {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                context.startActivity(intent)
            }
            mapOf(
                "ok" to true,
                "launchedClockUi" to true,
                "message" to "Opened system alarms in your Clock app.",
            )
        } catch (e: Exception) {
            mapOf(
                "ok" to false,
                "errorCode" to "LAUNCH_BLOCKED",
                "message" to "Could not open Clock app directly: ${e.message ?: "screen locked"}.",
            )
        }
    }

    private fun postClockFallbackNotification(
        context: Context,
        alarmIntent: Intent,
        formattedTime: String,
        label: String?,
        isLocked: Boolean,
    ): Map<String, Any> {
        ReminderAlarmReceiver.ensureChannel(context)
        alarmIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        val requestCode = FALLBACK_NOTIFICATION_BASE + (System.currentTimeMillis() % 10_000).toInt()
        val pi = PendingIntent.getActivity(
            context,
            requestCode,
            alarmIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val title = if (!label.isNullOrBlank()) {
            "Confirm $formattedTime alarm: $label"
        } else {
            "Confirm $formattedTime alarm"
        }
        val body = if (isLocked) {
            "Unlock your phone and tap to set this alarm in your Clock app."
        } else {
            "Tap to open your Clock app and save the $formattedTime alarm."
        }
        val notification = NotificationCompat.Builder(context, ReminderAlarmReceiver.CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_velora)
            .setContentTitle(title)
            .setContentText(body)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .setContentIntent(pi)
            .build()

        return try {
            NotificationManagerCompat.from(context).notify(requestCode, notification)
            mapOf(
                "ok" to true,
                "launchedClockUi" to false,
                "fallbackNotificationPosted" to true,
                "message" to "Posted a notification to confirm the $formattedTime alarm in your Clock app.",
            )
        } catch (_: SecurityException) {
            mapOf(
                "ok" to false,
                "errorCode" to "CLOCK_LAUNCH_BLOCKED",
                "message" to "Could not launch the Clock app from the lock screen and notification permission is off.",
            )
        }
    }
}
