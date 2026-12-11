package dev.akhlasahmed.velora.flutter

import android.Manifest
import android.app.Activity
import android.app.ActivityOptions
import android.app.KeyguardManager
import android.app.role.RoleManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.service.voice.VoiceInteractionService
import android.util.Log
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference
import java.util.UUID

data class AssistantToolAction(
    val callId: String,
    val toolName: String,
    val displayName: String,
    val status: String,
    val summary: String,
    val confirmationId: String? = null,
    val requiredActionType: String? = null,
    val requiredActionLabel: String? = null,
) {
    companion object {
        fun fromMap(map: Map<*, *>): AssistantToolAction = AssistantToolAction(
            callId = map["callId"] as? String ?: "",
            toolName = map["toolName"] as? String ?: "",
            displayName = map["displayName"] as? String ?: "Action",
            status = map["status"] as? String ?: "running",
            summary = map["summary"] as? String ?: "",
            confirmationId = map["confirmationId"] as? String,
            requiredActionType = map["requiredActionType"] as? String,
            requiredActionLabel = map["requiredActionLabel"] as? String,
        )
    }
}

data class AssistantPanelState(
    val invocationId: String? = null,
    val active: Boolean = false,
    val callState: String = "disconnected",
    val muted: Boolean = false,
    val isPlaying: Boolean = false,
    val audioLevel: Double = 0.0,
    val personaName: String = "Companion",
    val voiceName: String = "Puck",
    val userCaption: String = "",
    val modelCaption: String = "",
    val error: String? = null,
    val actionLabel: String? = null,
    val actionType: String? = null,
    val toolActions: List<AssistantToolAction> = emptyList(),
) {
    companion object {
        fun fromMap(map: Map<*, *>): AssistantPanelState {
            val rawTools = map["toolActions"] as? List<*>
            val parsedTools = rawTools?.mapNotNull { entry ->
                (entry as? Map<*, *>)?.let { AssistantToolAction.fromMap(it) }
            } ?: emptyList()
            return AssistantPanelState(
                invocationId = map["invocationId"] as? String,
                active = map["active"] as? Boolean ?: false,
                callState = map["callState"] as? String ?: "disconnected",
                muted = map["muted"] as? Boolean ?: false,
                isPlaying = map["isPlaying"] as? Boolean ?: false,
                audioLevel = (map["audioLevel"] as? Number)?.toDouble() ?: 0.0,
                personaName = map["personaName"] as? String ?: "Companion",
                voiceName = map["voiceName"] as? String ?: "Puck",
                userCaption = map["userCaption"] as? String ?: "",
                modelCaption = map["modelCaption"] as? String ?: "",
                error = map["error"] as? String,
                actionLabel = map["actionLabel"] as? String,
                actionType = map["actionType"] as? String,
                toolActions = parsedTools,
            )
        }
    }
}

object AssistantCoordinator {
    const val CHANNEL = "dev.akhlasahmed.velora.flutter/assistant"
    const val EXTRA_ROUTE = "velora_route"
    const val REQ_ROLE_ASSISTANT = 4101
    const val REQ_MIC_PERMISSION = 4102
    const val REQ_NOTIFICATION_PERMISSION = 4103
    const val REQ_CONTACTS_PERMISSION = 4104

    private val mainHandler = Handler(Looper.getMainLooper())
    private var channel: MethodChannel? = null
    private var appContext: Context? = null
    private var flutterReady = false
    private val pendingCalls = mutableListOf<Pair<String, Any?>>()

    private var activityRef: WeakReference<MainActivity>? = null
    private var pendingRoleResult: MethodChannel.Result? = null
    private var pendingMicResult: MethodChannel.Result? = null
    private var pendingNotificationResult: MethodChannel.Result? = null
    private var pendingContactsResult: MethodChannel.Result? = null
    private var pendingLaunchRoute: String? = null
    private var pendingForegroundStart: Pair<String, MethodChannel.Result>? = null

    private var sessionListener: ((AssistantPanelState) -> Unit)? = null
    var closeSessionPanel: (() -> Unit)? = null
    var minimizeSessionPanel: (() -> Unit)? = null
    private var serviceListener: ((AssistantPanelState) -> Unit)? = null

    @Volatile
    var currentState: AssistantPanelState = AssistantPanelState()
        private set

    @Volatile
    var activeInvocationId: String? = null
        private set

    fun attachEngine(context: Context, engine: FlutterEngine) {
        appContext = context.applicationContext
        val methodChannel = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
        channel = methodChannel
        methodChannel.setMethodCallHandler(::handleMethodCall)
    }

    fun registerActivity(activity: MainActivity) {
        activityRef = WeakReference(activity)
    }

    fun currentActivity(): Activity? = activityRef?.get()

    fun unregisterActivity(activity: MainActivity) {
        if (activityRef?.get() === activity) {
            activityRef = null
        }
    }

    fun consumePendingLaunchRoute(): String? {
        val route = pendingLaunchRoute
        pendingLaunchRoute = null
        return route
    }

    fun setSessionListener(listener: ((AssistantPanelState) -> Unit)?) {
        sessionListener = listener
        listener?.invoke(currentState)
    }

    fun setServiceListener(listener: ((AssistantPanelState) -> Unit)?) {
        serviceListener = listener
        listener?.invoke(currentState)
    }

    fun newInvocationId(): String = UUID.randomUUID().toString()

    fun isDeviceLocked(context: Context): Boolean {
        val km = context.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
        return km?.isKeyguardLocked == true
    }

    fun invokeAssistant(context: Context, invocationId: String) {
        if (currentState.active && currentState.invocationId != null) return
        Log.d("VeloraAssistant", "invokeAssistant id=$invocationId flutterReady=$flutterReady")
        val appCtx = context.applicationContext
        VeloraApplication.getOrCreateEngine(appCtx)
        activeInvocationId = invocationId
        currentState = currentState.copy(
            invocationId = invocationId,
            active = true,
            callState = "connecting",
            userCaption = "",
            modelCaption = "",
            error = null,
            actionLabel = null,
            actionType = null,
            toolActions = emptyList(),
        )
        notifyListeners()
        dispatchToFlutter(
            "invokeAssistant",
            mapOf(
                "invocationId" to invocationId,
                "timestampMs" to System.currentTimeMillis(),
            ),
        )
    }

    fun toggleMute(invocationId: String? = activeInvocationId) {
        if (invocationId != null && activeInvocationId != null && invocationId != activeInvocationId) {
            return
        }
        dispatchToFlutter("toggleMute", mapOf("invocationId" to invocationId))
    }

    fun endAssistantSession(invocationId: String? = activeInvocationId) {
        if (invocationId != null && activeInvocationId != null && invocationId != activeInvocationId) {
            return
        }
        dispatchToFlutter("endAssistantSession", mapOf("invocationId" to invocationId))
    }

    fun confirmToolAction(invocationId: String? = activeInvocationId, confirmationId: String) {
        if (invocationId != null && activeInvocationId != null && invocationId != activeInvocationId) {
            return
        }
        dispatchToFlutter(
            "confirmToolAction",
            mapOf(
                "invocationId" to invocationId,
                "confirmationId" to confirmationId,
            ),
        )
    }

    fun cancelToolAction(invocationId: String? = activeInvocationId, confirmationId: String) {
        if (invocationId != null && activeInvocationId != null && invocationId != activeInvocationId) {
            return
        }
        dispatchToFlutter(
            "cancelToolAction",
            mapOf(
                "invocationId" to invocationId,
                "confirmationId" to confirmationId,
            ),
        )
    }

    fun closeVoiceSession(invocationId: String) {
        if (invocationId != activeInvocationId) return
        endAssistantSession(invocationId)
        closeSessionPanel?.invoke()
        activityRef?.get()?.finishAndRemoveTask()
    }

    fun reportForegroundStart(id: String, started: Boolean) {
        val request = pendingForegroundStart ?: return
        if (request.first != id) return
        pendingForegroundStart = null
        request.second.success(started)
    }

    fun isForegroundStartPending(id: String): Boolean = pendingForegroundStart?.first == id

    fun notifyRoleChanged(isDefault: Boolean) {
        dispatchToFlutter("assistantRoleChanged", mapOf("isDefault" to isDefault))
    }

    fun navigateToRoute(route: String) {
        if (flutterReady) {
            dispatchToFlutter("openMainApp", mapOf("route" to route))
        } else {
            pendingLaunchRoute = route
        }
    }

    fun openMainApp(
        context: Context,
        route: String = "/home",
        smoothTransition: Boolean = true,
    ) {
        val appCtx = context.applicationContext
        val intent = Intent(appCtx, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
            putExtra(EXTRA_ROUTE, route)
        }
        if (smoothTransition) {
            val opts = ActivityOptions.makeCustomAnimation(
                appCtx,
                android.R.anim.fade_in,
                0,
            )
            appCtx.startActivity(intent, opts.toBundle())
        } else {
            appCtx.startActivity(intent)
        }
    }

    fun handleActivityResult(requestCode: Int, resultCode: Int) {
        if (requestCode == REQ_ROLE_ASSISTANT) {
            val result = pendingRoleResult
            pendingRoleResult = null
            val ctx = appContext ?: activityRef?.get()
            val granted = resultCode == Activity.RESULT_OK ||
                (ctx != null && isDefaultAssistant(ctx))
            result?.success(granted)
        }
    }

    fun handlePermissionsResult(requestCode: Int, grantResults: IntArray) {
        val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        when (requestCode) {
            REQ_MIC_PERMISSION -> {
                pendingMicResult?.success(granted)
                pendingMicResult = null
            }
            REQ_NOTIFICATION_PERMISSION -> {
                pendingNotificationResult?.success(granted)
                pendingNotificationResult = null
            }
            REQ_CONTACTS_PERMISSION -> {
                pendingContactsResult?.success(granted)
                pendingContactsResult = null
                appContext?.let { NativeToolChannel.notifyPermissionStateChanged(it) }
            }
        }
    }

    fun getAssistantStatus(context: Context): Map<String, Any> {
        val roleSupported = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val rm = context.getSystemService(RoleManager::class.java)
            rm?.isRoleAvailable(RoleManager.ROLE_ASSISTANT) == true
        } else {
            false
        }
        val micGranted = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.RECORD_AUDIO,
        ) == PackageManager.PERMISSION_GRANTED

        val notifPermGranted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
        val notificationsEnabled = AssistantForegroundService.notificationsAvailable(context) && notifPermGranted

        return mapOf(
            "supported" to true,
            "isDefaultAssistant" to isDefaultAssistant(context),
            "microphoneGranted" to micGranted,
            "notificationsEnabled" to notificationsEnabled,
            "roleSupported" to roleSupported,
            "canRequestPermissions" to (activityRef?.get() != null),
        )
    }

    fun isDefaultAssistant(context: Context): Boolean {
        val serviceComponent = ComponentName(context, AssistantVoiceInteractionService::class.java)
        if (VoiceInteractionService.isActiveService(context, serviceComponent)) {
            return true
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val rm = context.getSystemService(RoleManager::class.java)
            if (rm?.isRoleHeld(RoleManager.ROLE_ASSISTANT) == true) {
                return true
            }
        }
        val setting = Settings.Secure.getString(context.contentResolver, "assistant")
        if (!setting.isNullOrBlank()) {
            val parsed = ComponentName.unflattenFromString(setting)
            if (parsed?.packageName == context.packageName) {
                return true
            }
        }
        return false
    }

    private fun handleMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val ctx = appContext ?: activityRef?.get()
        when (call.method) {
            "signalFlutterReady" -> {
                Log.d("VeloraAssistant", "signalFlutterReady received, pending=${pendingCalls.size}")
                flutterReady = true
                flushPendingCalls()
                val launchRoute = consumePendingLaunchRoute()
                if (launchRoute != null) {
                    dispatchToFlutter("openMainApp", mapOf("route" to launchRoute))
                }
                result.success(true)
            }
            "getAssistantStatus" -> {
                if (ctx == null) {
                    result.success(mapOf("supported" to false))
                } else {
                    result.success(getAssistantStatus(ctx))
                }
            }
            "requestDefaultAssistant" -> requestDefaultAssistant(result)
            "openAssistantSettings" -> {
                result.success(openAssistantSettingsInternal(ctx))
            }
            "requestMicrophonePermission" -> requestMicrophonePermission(result)
            "requestNotificationPermission" -> requestNotificationPermission(result)
            "requestContactsPermission" -> requestContactsPermission(result)
            "openAppNotificationSettings" -> {
                result.success(openNotificationSettingsInternal(ctx))
            }
            "startForegroundService" -> {
                if (ctx == null) {
                    result.success(false)
                    return
                }
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val id = args["invocationId"] as? String
                if (id.isNullOrBlank() || pendingForegroundStart != null) {
                    result.success(false)
                    return
                }
                val request = id to result
                pendingForegroundStart = request
                val requested = AssistantForegroundService.start(
                    ctx,
                    invocationId = id,
                    personaName = args["personaName"] as? String ?: "Companion",
                    muted = args["muted"] as? Boolean ?: false,
                )
                if (!requested) {
                    reportForegroundStart(id, false)
                } else {
                    mainHandler.postDelayed({
                        if (pendingForegroundStart === request) {
                            reportForegroundStart(id, false)
                        }
                    }, 5_000L)
                }
            }
            "updateSessionState" -> {
                val args = call.arguments as? Map<*, *>
                if (args != null) {
                    val next = AssistantPanelState.fromMap(args)
                    Log.d("VeloraAssistant", "updateSessionState callState=${next.callState} active=${next.active} err=${next.error}")
                    currentState = next
                    if (next.invocationId != null) {
                        activeInvocationId = next.invocationId
                    } else if (!next.active) {
                        activeInvocationId = null
                    }
                    notifyListeners()
                }
                result.success(true)
            }
            "openMainApp" -> {
                val args = call.arguments as? Map<*, *>
                val route = (args?.get("route") as? String)?.takeIf { it.startsWith("/") } ?: "/home"
                if (ctx != null) {
                    minimizeSessionPanel?.invoke()
                    openMainApp(ctx, route)
                    result.success(true)
                } else {
                    result.success(false)
                }
            }
            "stopForegroundService" -> {
                if (ctx != null) {
                    AssistantForegroundService.stop(ctx)
                }
                if (!currentState.active) {
                    activeInvocationId = null
                }
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun requestDefaultAssistant(result: MethodChannel.Result) {
        val activity = activityRef?.get()
        if (activity == null) {
            result.success(openAssistantSettingsInternal(appContext))
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val rm = activity.getSystemService(RoleManager::class.java)
            if (rm != null && rm.isRoleAvailable(RoleManager.ROLE_ASSISTANT)) {
                if (rm.isRoleHeld(RoleManager.ROLE_ASSISTANT)) {
                    result.success(true)
                    return
                }
                pendingRoleResult?.success(false)
                pendingRoleResult = result
                val intent = rm.createRequestRoleIntent(RoleManager.ROLE_ASSISTANT)
                activity.startActivityForResult(intent, REQ_ROLE_ASSISTANT)
                return
            }
        }
        result.success(openAssistantSettingsInternal(activity))
    }

    private fun requestMicrophonePermission(result: MethodChannel.Result) {
        val activity = activityRef?.get()
        val ctx = activity ?: appContext
        if (ctx != null && ContextCompat.checkSelfPermission(
                ctx,
                Manifest.permission.RECORD_AUDIO,
            ) == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        if (activity == null) {
            result.success(false)
            return
        }
        pendingMicResult?.success(false)
        pendingMicResult = result
        ActivityCompat.requestPermissions(
            activity,
            arrayOf(Manifest.permission.RECORD_AUDIO),
            REQ_MIC_PERMISSION,
        )
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        val activity = activityRef?.get()
        val ctx = activity ?: appContext
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            val enabled = ctx != null && AssistantForegroundService.notificationsAvailable(ctx)
            if (!enabled) openNotificationSettingsInternal(ctx)
            result.success(enabled)
            return
        }
        if (ctx != null && ContextCompat.checkSelfPermission(
                ctx,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED
        ) {
            val enabled = AssistantForegroundService.notificationsAvailable(ctx)
            if (!enabled) openNotificationSettingsInternal(ctx)
            result.success(enabled)
            return
        }
        if (activity == null) {
            result.success(false)
            return
        }
        pendingNotificationResult?.success(false)
        pendingNotificationResult = result
        ActivityCompat.requestPermissions(
            activity,
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            REQ_NOTIFICATION_PERMISSION,
        )
    }

    private fun requestContactsPermission(result: MethodChannel.Result) {
        val activity = activityRef?.get()
        val ctx = activity ?: appContext
        if (ctx != null && ContactSearchBridge.hasContactsPermission(ctx)) {
            result.success(true)
            return
        }
        if (activity == null) {
            result.success(false)
            return
        }
        pendingContactsResult?.success(false)
        pendingContactsResult = result
        ActivityCompat.requestPermissions(
            activity,
            arrayOf(Manifest.permission.READ_CONTACTS),
            REQ_CONTACTS_PERMISSION,
        )
    }

    private fun openAssistantSettingsInternal(context: Context?): Boolean {
        if (context == null) return false
        val intents = listOf(
            Intent(Settings.ACTION_VOICE_INPUT_SETTINGS),
            Intent(Settings.ACTION_MANAGE_DEFAULT_APPS_SETTINGS),
            Intent(Settings.ACTION_SETTINGS),
        )
        for (intent in intents) {
            try {
                if (context !is Activity) {
                    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                context.startActivity(intent)
                return true
            } catch (_: Exception) {
                continue
            }
        }
        return false
    }

    private fun openNotificationSettingsInternal(context: Context?): Boolean {
        if (context == null) return false
        val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
            putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
            if (context !is Activity) addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            context.startActivity(intent)
            true
        } catch (_: Exception) {
            try {
                val fallback = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                    data = Uri.fromParts("package", context.packageName, null)
                    if (context !is Activity) addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                context.startActivity(fallback)
                true
            } catch (_: Exception) {
                false
            }
        }
    }

    private fun dispatchToFlutter(method: String, arguments: Any?) {
        mainHandler.post {
            val ch = channel
            if (!flutterReady || ch == null) {
                Log.d("VeloraAssistant", "Queueing $method (flutterReady=$flutterReady ch=${ch != null})")
                pendingCalls.add(method to arguments)
                return@post
            }
            Log.d("VeloraAssistant", "Dispatching $method to Flutter")
            ch.invokeMethod(method, arguments)
        }
    }

    private fun flushPendingCalls() {
        mainHandler.post {
            val ch = channel ?: return@post
            if (pendingCalls.isEmpty()) return@post
            val queued = pendingCalls.toList()
            pendingCalls.clear()
            for ((method, args) in queued) {
                ch.invokeMethod(method, args)
            }
        }
    }

    private fun notifyListeners() {
        mainHandler.post {
            val snapshot = currentState
            sessionListener?.invoke(snapshot)
            serviceListener?.invoke(snapshot)
        }
    }
}
