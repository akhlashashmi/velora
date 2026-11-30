package dev.akhlasahmed.velora.flutter

import android.service.voice.VoiceInteractionService

class AssistantVoiceInteractionService : VoiceInteractionService() {
    override fun onReady() {
        super.onReady()
        VeloraApplication.getOrCreateEngine(this)
        AssistantCoordinator.notifyRoleChanged(true)
    }

    override fun onShutdown() {
        AssistantCoordinator.notifyRoleChanged(false)
        super.onShutdown()
    }
}
