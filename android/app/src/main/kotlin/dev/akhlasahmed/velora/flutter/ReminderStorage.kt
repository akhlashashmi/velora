package dev.akhlasahmed.velora.flutter

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

data class NativeReminderRecord(
    val id: Int,
    val title: String,
    val notes: String,
    val triggerAtMillis: Long,
    val repeatRule: String,
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id)
        put("title", title)
        put("notes", notes)
        put("triggerAtMillis", triggerAtMillis)
        put("repeatRule", repeatRule)
    }

    companion object {
        fun fromJson(obj: JSONObject): NativeReminderRecord? {
            val id = obj.optInt("id", -1)
            val title = obj.optString("title", "")
            val triggerAt = obj.optLong("triggerAtMillis", -1L)
            if (id <= 0 || title.isBlank() || triggerAt <= 0L) return null
            return NativeReminderRecord(
                id = id,
                title = title,
                notes = obj.optString("notes", ""),
                triggerAtMillis = triggerAt,
                repeatRule = obj.optString("repeatRule", "none"),
            )
        }
    }
}

data class PendingReminderEvent(
    val id: Int,
    val event: String,
    val triggerAtMillis: Long?,
    val occurredAtMillis: Long,
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id)
        put("event", event)
        if (triggerAtMillis != null) put("triggerAtMillis", triggerAtMillis)
        put("occurredAtMillis", occurredAtMillis)
    }

    fun toMap(): Map<String, Any> = buildMap {
        put("id", id)
        put("event", event)
        if (triggerAtMillis != null) put("triggerAtMillis", triggerAtMillis)
        put("occurredAtMillis", occurredAtMillis)
    }

    companion object {
        fun fromJson(obj: JSONObject): PendingReminderEvent? {
            val id = obj.optInt("id", -1)
            val event = obj.optString("event", "")
            if (id <= 0 || event.isBlank()) return null
            val triggerAt = if (obj.has("triggerAtMillis") && !obj.isNull("triggerAtMillis")) {
                obj.optLong("triggerAtMillis", -1L).takeIf { it > 0L }
            } else {
                null
            }
            val occurredAt = obj.optLong("occurredAtMillis", System.currentTimeMillis())
            return PendingReminderEvent(
                id = id,
                event = event,
                triggerAtMillis = triggerAt,
                occurredAtMillis = occurredAt,
            )
        }
    }
}

/**
 * Synchronous native mirror of scheduled reminders and background reminder events.
 * Uses commit() so writes survive immediate BroadcastReceiver process termination.
 */
object ReminderStorage {
    private const val PREFS = "velora_native_reminders"
    private const val KEY_LIST = "scheduled_reminders_json"
    private const val KEY_PENDING_EVENTS = "pending_reminder_events_json"

    @Synchronized
    fun getAll(context: Context): List<NativeReminderRecord> {
        val raw = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(KEY_LIST, null) ?: return emptyList()
        return try {
            val arr = JSONArray(raw)
            buildList {
                for (i in 0 until arr.length()) {
                    arr.optJSONObject(i)?.let { NativeReminderRecord.fromJson(it) }?.let(::add)
                }
            }
        } catch (_: Exception) {
            emptyList()
        }
    }

    @Synchronized
    fun saveAll(context: Context, items: List<NativeReminderRecord>) {
        val arr = JSONArray()
        items.forEach { arr.put(it.toJson()) }
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_LIST, arr.toString())
            .commit()
    }

    @Synchronized
    fun upsert(context: Context, record: NativeReminderRecord) {
        val updated = getAll(context).filterNot { it.id == record.id }.toMutableList()
        updated.add(record)
        saveAll(context, updated)
    }

    @Synchronized
    fun remove(context: Context, id: Int) {
        val updated = getAll(context).filterNot { it.id == id }
        saveAll(context, updated)
    }

    @Synchronized
    fun find(context: Context, id: Int): NativeReminderRecord? =
        getAll(context).firstOrNull { it.id == id }

    @Synchronized
    fun appendPendingEvent(
        context: Context,
        reminderId: Int,
        event: String,
        triggerAtMillis: Long?,
    ) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val existing = readPendingEvents(prefs).toMutableList()
        existing.add(
            PendingReminderEvent(
                id = reminderId,
                event = event,
                triggerAtMillis = triggerAtMillis,
                occurredAtMillis = System.currentTimeMillis(),
            ),
        )
        val arr = JSONArray()
        existing.forEach { arr.put(it.toJson()) }
        prefs.edit().putString(KEY_PENDING_EVENTS, arr.toString()).commit()
    }

    @Synchronized
    fun drainPendingEvents(context: Context): List<PendingReminderEvent> {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val events = readPendingEvents(prefs)
        if (events.isNotEmpty()) {
            prefs.edit().remove(KEY_PENDING_EVENTS).commit()
        }
        return events
    }

    private fun readPendingEvents(
        prefs: android.content.SharedPreferences,
    ): List<PendingReminderEvent> {
        val raw = prefs.getString(KEY_PENDING_EVENTS, null) ?: return emptyList()
        return try {
            val arr = JSONArray(raw)
            buildList {
                for (i in 0 until arr.length()) {
                    arr.optJSONObject(i)?.let { PendingReminderEvent.fromJson(it) }?.let(::add)
                }
            }
        } catch (_: Exception) {
            emptyList()
        }
    }
}
