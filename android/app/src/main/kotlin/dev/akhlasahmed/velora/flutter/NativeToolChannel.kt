package dev.akhlasahmed.velora.flutter

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

object NativeToolChannel {
    const val CHANNEL = "dev.akhlasahmed.velora.flutter/tools"

    private val mainHandler = Handler(Looper.getMainLooper())
    private var appContext: Context? = null
    private var channel: MethodChannel? = null

    fun attachEngine(context: Context, engine: FlutterEngine) {
        appContext = context.applicationContext
        val methodChannel = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
        channel = methodChannel
        methodChannel.setMethodCallHandler(::handleMethodCall)
    }

    fun notifyReminderEvent(reminderId: Int, event: String, newTriggerAtMillis: Long?) {
        val args = buildMap<String, Any> {
            put("id", reminderId)
            put("event", event)
            if (newTriggerAtMillis != null) put("triggerAtMillis", newTriggerAtMillis)
        }
        mainHandler.post {
            channel?.invokeMethod("onReminderEvent", args)
        }
    }

    fun notifyPermissionStateChanged(context: Context) {
        val status = getPermissionsStatus(context)
        mainHandler.post {
            channel?.invokeMethod("onPermissionStatusChanged", status)
        }
    }

    fun getPermissionsStatus(context: Context): Map<String, Any> {
        val notifPermGranted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
        val notificationsEnabled =
            AssistantForegroundService.notificationsAvailable(context) && notifPermGranted

        return mapOf(
            "supported" to true,
            "notificationsGranted" to notificationsEnabled,
            "exactAlarmsGranted" to ExactAlarmScheduler.canScheduleExactAlarms(context),
            "clockAppAvailable" to SystemAlarmBridge.isClockAppAvailable(context),
        )
    }

    private fun handleMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val ctx = appContext
        if (ctx == null) {
            result.error("NO_CONTEXT", "Application context unavailable.", null)
            return
        }

        when (call.method) {
            "getToolPermissionsStatus" -> {
                result.success(getPermissionsStatus(ctx))
            }

            "requestExactAlarmPermission" -> {
                result.success(ExactAlarmScheduler.openExactAlarmSettings(ctx))
            }

            "setSystemAlarm" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val hour = (args["hour"] as? Number)?.toInt() ?: -1
                val minute = (args["minute"] as? Number)?.toInt() ?: -1
                if (hour !in 0..23 || minute !in 0..59) {
                    result.error("INVALID_TIME", "Hour or minute out of valid range.", null)
                    return
                }
                val label = args["label"] as? String
                val rawDays = args["days"] as? List<*>
                val days = rawDays?.mapNotNull { (it as? Number)?.toInt() }
                val skipUi = args["skipUi"] as? Boolean ?: false
                result.success(
                    SystemAlarmBridge.setSystemAlarm(
                        context = ctx,
                        activity = AssistantCoordinator.currentActivity(),
                        hour = hour,
                        minute = minute,
                        label = label,
                        days = days,
                        skipUi = skipUi,
                    ),
                )
            }

            "openSystemAlarms" -> {
                result.success(
                    SystemAlarmBridge.openSystemAlarms(
                        context = ctx,
                        activity = AssistantCoordinator.currentActivity(),
                    ),
                )
            }

            "scheduleReminderAlarm" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val id = (args["id"] as? Number)?.toInt() ?: -1
                val title = args["title"] as? String ?: ""
                val notes = args["notes"] as? String ?: ""
                val triggerAtMillis = (args["triggerAtMillis"] as? Number)?.toLong() ?: -1L
                val repeatRule = args["repeatRule"] as? String ?: "none"
                if (id <= 0 || title.isBlank() || triggerAtMillis <= 0L) {
                    result.success(false)
                    return
                }
                result.success(
                    ExactAlarmScheduler.schedule(
                        ctx,
                        NativeReminderRecord(id, title, notes, triggerAtMillis, repeatRule),
                    ),
                )
            }

            "cancelReminderAlarm" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val id = (args["id"] as? Number)?.toInt() ?: -1
                if (id > 0) ExactAlarmScheduler.cancel(ctx, id)
                result.success(true)
            }

            "syncScheduledReminders" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val rawList = args["reminders"] as? List<*> ?: emptyList<Any>()
                val records = rawList.mapNotNull { item ->
                    val map = item as? Map<*, *> ?: return@mapNotNull null
                    val id = (map["id"] as? Number)?.toInt() ?: return@mapNotNull null
                    val title = map["title"] as? String ?: return@mapNotNull null
                    val trigger = (map["triggerAtMillis"] as? Number)?.toLong() ?: return@mapNotNull null
                    NativeReminderRecord(
                        id = id,
                        title = title,
                        notes = map["notes"] as? String ?: "",
                        triggerAtMillis = trigger,
                        repeatRule = map["repeatRule"] as? String ?: "none",
                    )
                }
                ReminderStorage.saveAll(ctx, records)
                ExactAlarmScheduler.rescheduleAll(ctx, fireMissed = false)
                result.success(true)
            }

            else -> result.notImplemented()
        }
    }
}
