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

/**
 * Lightweight native mirror of scheduled reminders so [ReminderBootReceiver]
 * can restore exact alarms immediately after reboot without starting Dart.
 */
object ReminderStorage {
    private const val PREFS = "velora_native_reminders"
    private const val KEY_LIST = "scheduled_reminders_json"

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
            .apply()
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
}
