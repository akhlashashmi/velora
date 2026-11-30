package dev.akhlasahmed.velora.flutter

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat

class AssistantForegroundService : Service() {
    companion object {
        private const val CHANNEL_ID = "velora_assistant_session"
        private const val NOTIFICATION_ID = 4100
        private const val ACTION_START = "dev.akhlasahmed.velora.action.START"
        private const val ACTION_OPEN = "dev.akhlasahmed.velora.action.OPEN"
        private const val ACTION_TOGGLE_MUTE = "dev.akhlasahmed.velora.action.TOGGLE_MUTE"
        private const val ACTION_END = "dev.akhlasahmed.velora.action.END"
        private const val EXTRA_INVOCATION_ID = "invocation_id"
        private const val EXTRA_PERSONA_NAME = "persona_name"
        private const val EXTRA_MUTED = "muted"

        fun start(
            context: Context,
            invocationId: String?,
            personaName: String,
            voiceName: String,
            muted: Boolean,
        ): Boolean {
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

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        ensureChannel()
        AssistantCoordinator.setServiceListener { state ->
            if (!state.active &&
                (state.callState == "disconnected" || state.callState == "error")
            ) {
                stopForegroundAndSelf()
                return@setServiceListener
            }
            currentInvocationId = state.invocationId ?: currentInvocationId
            currentPersonaName = state.personaName
            currentMuted = state.muted
            currentCallState = state.callState
            updateNotification()
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_OPEN -> {
                AssistantCoordinator.openMainApp(this, "/home")
                return START_NOT_STICKY
            }
            ACTION_TOGGLE_MUTE -> {
                val id = intent.getStringExtra(EXTRA_INVOCATION_ID)
                AssistantCoordinator.toggleMute(id)
                return START_NOT_STICKY
            }
            ACTION_END -> {
                val id = intent.getStringExtra(EXTRA_INVOCATION_ID)
                AssistantCoordinator.endAssistantSession(id)
                stopForegroundAndSelf()
                return START_NOT_STICKY
            }
            ACTION_START, null -> {
                currentInvocationId = intent?.getStringExtra(EXTRA_INVOCATION_ID)
                    ?: AssistantCoordinator.activeInvocationId
                currentPersonaName = intent?.getStringExtra(EXTRA_PERSONA_NAME)
                    ?: AssistantCoordinator.currentState.personaName
                currentMuted = intent?.getBooleanExtra(EXTRA_MUTED, false) ?: false
                currentCallState = AssistantCoordinator.currentState.callState

                acquireWakeLock()
                val notification = buildNotification()
                val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                } else {
                    0
                }
                ServiceCompat.startForeground(this, NOTIFICATION_ID, notification, type)
                return START_NOT_STICKY
            }
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        AssistantCoordinator.setServiceListener(null)
        releaseWakeLock()
        super.onDestroy()
    }

    private fun stopForegroundAndSelf() {
        releaseWakeLock()
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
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

        val openIntent = PendingIntent.getService(
            this,
            1,
            Intent(this, AssistantForegroundService::class.java).apply {
                action = ACTION_OPEN
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val muteIntent = PendingIntent.getService(
            this,
            2,
            Intent(this, AssistantForegroundService::class.java).apply {
                action = ACTION_TOGGLE_MUTE
                putExtra(EXTRA_INVOCATION_ID, currentInvocationId)
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val endIntent = PendingIntent.getService(
            this,
            3,
            Intent(this, AssistantForegroundService::class.java).apply {
                action = ACTION_END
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
