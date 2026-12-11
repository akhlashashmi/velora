package dev.akhlasahmed.velora.flutter

import android.app.Application
import android.content.Context
import android.util.Log
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor

class VeloraApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        ReminderAlarmReceiver.ensureChannel(this)
        val loader = FlutterInjector.instance().flutterLoader()
        if (!loader.initialized()) {
            loader.startInitialization(this)
            loader.ensureInitializationComplete(this, null)
        }
    }

    companion object {
        const val SHARED_ENGINE_ID = "velora_shared_engine"

        @Synchronized
        fun getOrCreateEngine(context: Context): FlutterEngine {
            val cache = FlutterEngineCache.getInstance()
            cache.get(SHARED_ENGINE_ID)?.let { return it }

            val appContext = context.applicationContext
            val loader = FlutterInjector.instance().flutterLoader()
            if (!loader.initialized()) {
                loader.startInitialization(appContext)
                loader.ensureInitializationComplete(appContext, null)
            }

            Log.d("VeloraAssistant", "Creating shared FlutterEngine")
            val engine = FlutterEngine(appContext)
            AssistantCoordinator.attachEngine(appContext, engine)
            NativeToolChannel.attachEngine(appContext, engine)
            if (!engine.dartExecutor.isExecutingDart) {
                engine.dartExecutor.executeDartEntrypoint(
                    DartExecutor.DartEntrypoint.createDefault()
                )
            }
            Log.d("VeloraAssistant", "Shared FlutterEngine executingDart=${engine.dartExecutor.isExecutingDart}")
            cache.put(SHARED_ENGINE_ID, engine)
            return engine
        }
    }
}
