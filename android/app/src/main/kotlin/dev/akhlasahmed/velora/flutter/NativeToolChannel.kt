package dev.akhlasahmed.velora.flutter

import android.content.Context
import android.os.Handler
import android.os.Looper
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

    fun notifyReminderEvent(
        context: Context,
        reminderId: Int,
        event: String,
        newTriggerAtMillis: Long?,
    ) {
        val activeChannel = channel
        if (activeChannel == null) {
            ReminderStorage.appendPendingEvent(
                context = context.applicationContext,
                reminderId = reminderId,
                event = event,
                triggerAtMillis = newTriggerAtMillis,
            )
            return
        }
        val args = buildMap<String, Any> {
            put("id", reminderId)
            put("event", event)
            if (newTriggerAtMillis != null) put("triggerAtMillis", newTriggerAtMillis)
        }
        mainHandler.post {
            try {
                activeChannel.invokeMethod("onReminderEvent", args)
            } catch (_: Exception) {
                ReminderStorage.appendPendingEvent(
                    context = context.applicationContext,
                    reminderId = reminderId,
                    event = event,
                    triggerAtMillis = newTriggerAtMillis,
                )
            }
        }
    }

    fun notifyPermissionStateChanged(context: Context) {
        val status = getPermissionsStatus(context)
        mainHandler.post {
            channel?.invokeMethod("onPermissionStatusChanged", status)
        }
    }

    fun getPermissionsStatus(context: Context): Map<String, Any> {
        val notificationsEnabled =
            ReminderAlarmReceiver.reminderNotificationsAvailable(context)

        return mapOf(
            "supported" to true,
            "notificationsGranted" to notificationsEnabled,
            "exactAlarmsGranted" to ExactAlarmScheduler.canScheduleExactAlarms(context),
            "clockAppAvailable" to SystemAlarmBridge.isClockAppAvailable(context),
            "contactsGranted" to ContactSearchBridge.hasContactsPermission(context),
            "whatsappAvailable" to CommunicationBridge.isWhatsAppInstalled(context),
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

            "openAppSettings" -> {
                result.success(ExactAlarmScheduler.openAppDetailsSettings(ctx))
            }

            "sendTestNotification" -> {
                result.success(ReminderAlarmReceiver.showTestNotification(ctx, fromAlarm = false))
            }

            "scheduleTestReminder" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val delaySeconds = (args["delaySeconds"] as? Number)?.toInt() ?: 10
                result.success(ExactAlarmScheduler.scheduleTestAlarm(ctx, delaySeconds))
            }

            "drainPendingReminderEvents" -> {
                val events = ReminderStorage.drainPendingEvents(ctx).map { it.toMap() }
                result.success(events)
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

            "searchContacts" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val query = args["query"] as? String ?: ""
                val limit = (args["limit"] as? Number)?.toInt() ?: 5
                result.success(ContactSearchBridge.searchContacts(ctx, query, limit))
            }

            "openDialer" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val phoneNumber = args["phoneNumber"] as? String ?: ""
                result.success(
                    CommunicationBridge.openDialer(
                        context = ctx,
                        activity = AssistantCoordinator.currentActivity(),
                        phoneNumber = phoneNumber,
                    ),
                )
            }

            "composeSms" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val phoneNumber = args["phoneNumber"] as? String ?: ""
                val message = args["message"] as? String ?: ""
                result.success(
                    CommunicationBridge.composeSms(
                        context = ctx,
                        activity = AssistantCoordinator.currentActivity(),
                        phoneNumber = phoneNumber,
                        message = message,
                    ),
                )
            }

            "composeWhatsApp" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val phoneNumber = args["phoneNumber"] as? String ?: ""
                val message = args["message"] as? String ?: ""
                result.success(
                    CommunicationBridge.composeWhatsApp(
                        context = ctx,
                        activity = AssistantCoordinator.currentActivity(),
                        phoneNumber = phoneNumber,
                        message = message,
                    ),
                )
            }

            "composeEmail" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val to = args["to"] as? String ?: ""
                val subject = args["subject"] as? String ?: ""
                val body = args["body"] as? String ?: ""
                result.success(
                    CommunicationBridge.composeEmail(
                        context = ctx,
                        activity = AssistantCoordinator.currentActivity(),
                        to = to,
                        subject = subject,
                        body = body,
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
