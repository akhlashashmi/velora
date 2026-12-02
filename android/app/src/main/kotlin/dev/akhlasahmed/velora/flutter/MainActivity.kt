package dev.akhlasahmed.velora.flutter

import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun provideFlutterEngine(context: Context): FlutterEngine {
        return VeloraApplication.getOrCreateEngine(context)
    }

    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        volumeControlStream = AudioManager.STREAM_MUSIC
        AssistantCoordinator.registerActivity(this)
        handleIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent)
    }

    override fun onResume() {
        super.onResume()
        AssistantCoordinator.registerActivity(this)
    }

    override fun onDestroy() {
        AssistantCoordinator.unregisterActivity(this)
        super.onDestroy()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        AssistantCoordinator.handleActivityResult(requestCode, resultCode)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        AssistantCoordinator.handlePermissionsResult(requestCode, grantResults)
    }

    private fun handleIntent(intent: Intent?) {
        if (intent == null) return
        val route = intent.getStringExtra(AssistantCoordinator.EXTRA_ROUTE)
        if (!route.isNullOrBlank()) {
            intent.removeExtra(AssistantCoordinator.EXTRA_ROUTE)
            AssistantCoordinator.navigateToRoute(route)
            return
        }
        when (intent.action) {
            Intent.ACTION_ASSIST,
            Intent.ACTION_VOICE_COMMAND -> {
                intent.action = null
                val invocationId = AssistantCoordinator.newInvocationId()
                AssistantCoordinator.invokeAssistant(this, invocationId)
            }
        }
    }
}
