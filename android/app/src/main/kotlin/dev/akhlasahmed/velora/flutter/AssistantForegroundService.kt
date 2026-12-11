package dev.akhlasahmed.velora.flutter

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.ServiceCompat

class AssistantForegroundService : Service() {
    companion object {
        private const val CHANNEL_ID = "velora_assistant_session"
        private const val NOTIFICATION_ID = 4100
        private const val ACTION_START = "dev.akhlasahmed.velora.action.START"
        private const val ACTION_TOGGLE_MUTE = "dev.akhlasahmed.velora.action.TOGGLE_MUTE"
        private const val ACTION_END = "dev.akhlasahmed.velora.action.END"
        private const val EXTRA_INVOCATION_ID = "invocation_id"
        private const val EXTRA_PERSONA_NAME = "persona_name"
        private const val EXTRA_MUTED = "muted"

        fun start(
            context: Context,
            invocationId: String,
            personaName: String,
            muted: Boolean,
        ): Boolean {
            if (!notificationsAvailable(context)) return false
            val intent = Intent(context, AssistantForegroundService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_INVOCATION_ID, invocationId)
                putExtra(EXTRA_PERSONA_NAME, personaName)
                putExtra(EXTRA_MUTED, muted)
            }
            return try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
                true
            } catch (_: Exception) {
                false
            }
        }

        fun notificationsAvailable(context: Context): Boolean {
            if (!NotificationManagerCompat.from(context).areNotificationsEnabled()) return false
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true
            val manager = context.getSystemService(NotificationManager::class.java)
            return manager?.getNotificationChannel(CHANNEL_ID)?.importance != NotificationManager.IMPORTANCE_NONE
        }

        fun stop(context: Context) {
            try {
                context.stopService(Intent(context, AssistantForegroundService::class.java))
            } catch (_: Exception) {
            }
        }
    }

    private var wakeLock: PowerManager.WakeLock? = null
    private var currentInvocationId: String? = null
    private var currentPersonaName: String = "Companion"
    private var currentMuted: Boolean = false
    private var currentCallState: String = "connecting"
    private var endRequested = false
    private val handler = Handler(Looper.getMainLooper())
    private val verifyNotification = object : Runnable {
        override fun run() {
            if (currentInvocationId == null || endRequested) return
            val manager = getSystemService(NotificationManager::class.java)
            if (!notificationsAvailable(this@AssistantForegroundService)) {
                requestEnd()
                return
            }
            // Android can dismiss even an ongoing notification. Restore its controls
            // while the voice session is still active.
            if (manager?.activeNotifications?.none { it.id == NOTIFICATION_ID } == true) {
                updateNotification()
            }
            handler.postDelayed(this, 2_000L)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        ensureChannel()
        AssistantCoordinator.setServiceListener { state ->
            if (endRequested || currentInvocationId == null ||
                state.invocationId != currentInvocationId || !state.active
            ) {
                return@setServiceListener
            }
            if (currentPersonaName == state.personaName && currentMuted == state.muted &&
                currentCallState == state.callState
            ) return@setServiceListener
            currentPersonaName = state.personaName
            currentMuted = state.muted
            currentCallState = state.callState
            updateNotification()
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_TOGGLE_MUTE -> {
                val id = intent.getStringExtra(EXTRA_INVOCATION_ID)
                if (id != null && id == currentInvocationId && !endRequested) {
                    AssistantCoordinator.toggleMute(id)
                } else if (currentInvocationId == null) {
                    stopSelf(startId)
                }
            }
            ACTION_END -> {
                val id = intent.getStringExtra(EXTRA_INVOCATION_ID)
                if (id != null && id == currentInvocationId) requestEnd()
                else if (currentInvocationId == null) stopSelf(startId)
            }
            ACTION_START -> {
                val id = intent.getStringExtra(EXTRA_INVOCATION_ID)
                if (id == null || !AssistantCoordinator.isForegroundStartPending(id)) {
                    if (currentInvocationId == null) stopSelf(startId)
                    return START_NOT_STICKY
                }
                if (!notificationsAvailable(this)) {
                    AssistantCoordinator.reportForegroundStart(id, false)
                    stopSelf(startId)
                    return START_NOT_STICKY
                }
                currentInvocationId = id
                endRequested = false
                currentPersonaName = intent.getStringExtra(EXTRA_PERSONA_NAME)
                    ?: AssistantCoordinator.currentState.personaName
                currentMuted = intent.getBooleanExtra(EXTRA_MUTED, false)
                currentCallState = "connecting"

                val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                } else {
                    0
                }
                try {
                    ServiceCompat.startForeground(this, NOTIFICATION_ID, buildNotification(), type)
                    acquireWakeLock()
                    handler.removeCallbacks(verifyNotification)
                    handler.postDelayed(verifyNotification, 2_000L)
                    AssistantCoordinator.reportForegroundStart(id, true)
                } catch (error: RuntimeException) {
                    android.util.Log.w("VeloraAssistant", "Could not start voice foreground service", error)
                    currentInvocationId = null
                    AssistantCoordinator.reportForegroundStart(id, false)
                    stopSelf(startId)
                }
            }
            else -> if (currentInvocationId == null) stopSelf(startId)
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        handler.removeCallbacks(verifyNotification)
        AssistantCoordinator.setServiceListener(null)
        val id = currentInvocationId
        if (!endRequested && id != null && AssistantCoordinator.currentState.active) {
            AssistantCoordinator.closeVoiceSession(id)
        }
        releaseWakeLock()
        super.onDestroy()
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        requestEnd()
        super.onTaskRemoved(rootIntent)
    }

    private fun requestEnd() {
        val id = currentInvocationId ?: return
        if (endRequested) return
        endRequested = true
        handler.removeCallbacks(verifyNotification)
        AssistantCoordinator.closeVoiceSession(id)
    }

    private fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) return
        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "velora:assistant_session").apply {
            setReferenceCounted(false)
            acquire(30 * 60 * 1000L) // 30-minute safety cap
        }
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
            }
        } catch (_: Exception) {
        }
        wakeLock = null
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Velora Assistant",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Active voice assistant session controls"
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun updateNotification() {
        val manager = getSystemService(NotificationManager::class.java) ?: return
        manager.notify(NOTIFICATION_ID, buildNotification())
    }

    private fun buildNotification(): Notification {
        val statusText = when {
            currentMuted -> "Muted"
            currentCallState == "connecting" -> "Connecting…"
            currentCallState == "speaking" -> "Speaking"
            currentCallState == "thinking" -> "Thinking…"
            else -> "Listening"
        }

        val openIntent = PendingIntent.getActivity(
            this,
            1,
            Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
                putExtra(AssistantCoordinator.EXTRA_ROUTE, "/home")
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val muteIntent = PendingIntent.getService(
            this,
            2,
            Intent(this, AssistantForegroundService::class.java).apply {
                action = ACTION_TOGGLE_MUTE
                data = Uri.fromParts("velora-call", currentInvocationId, null)
                putExtra(EXTRA_INVOCATION_ID, currentInvocationId)
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val endIntent = PendingIntent.getService(
            this,
            3,
            Intent(this, AssistantForegroundService::class.java).apply {
                action = ACTION_END
                data = Uri.fromParts("velora-call", currentInvocationId, null)
                putExtra(EXTRA_INVOCATION_ID, currentInvocationId)
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Velora · $currentPersonaName")
            .setContentText(statusText)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setContentIntent(openIntent)
            .addAction(0, "Open", openIntent)
            .addAction(0, if (currentMuted) "Unmute" else "Mute", muteIntent)
            .addAction(0, "End", endIntent)
            .build()
    }
}
