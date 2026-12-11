package dev.akhlasahmed.velora.flutter

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.provider.ContactsContract
import androidx.core.content.ContextCompat

/**
 * Privacy-first, on-device Android Contacts lookup.
 *
 * - Requires runtime [Manifest.permission.READ_CONTACTS] (never auto-enabled).
 * - Never dumps the full address book: rejects blank queries and caps results
 *   to at most [MAX_RESULTS] ranked matches.
 * - Matches display names, nicknames (e.g. "Mom", "Baba"), and partial phone digits.
 */
object ContactSearchBridge {
    private const val MAX_RESULTS = 5

    fun hasContactsPermission(context: Context): Boolean {
        return ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.READ_CONTACTS,
        ) == PackageManager.PERMISSION_GRANTED
    }

    fun searchContacts(
        context: Context,
        rawQuery: String,
        limit: Int = MAX_RESULTS,
    ): List<Map<String, Any>> {
        val query = rawQuery.trim()
        if (query.isEmpty() || !hasContactsPermission(context)) {
            return emptyList()
        }
        val cappedLimit = limit.coerceIn(1, MAX_RESULTS)
        val queryLower = query.lowercase()
        val queryDigits = query.filter { it.isDigit() }
        val resolver = context.contentResolver

        // Map contactId -> mutable contact info
        data class ContactAccumulator(
            val id: String,
            var name: String,
            var nickname: String = "",
            val phones: LinkedHashMap<String, String> = LinkedHashMap(),
            val emails: LinkedHashMap<String, String> = LinkedHashMap(),
            var bestScore: Int = 0,
        )

        val matched = LinkedHashMap<String, ContactAccumulator>()

        fun scoreText(candidate: String?): Int {
            if (candidate.isNullOrBlank()) return 0
            val lower = candidate.trim().lowercase()
            return when {
                lower == queryLower -> 100
                lower.startsWith(queryLower) -> 80
                lower.split(Regex("\\s+")).any { it == queryLower } -> 75
                lower.split(Regex("\\s+")).any { it.startsWith(queryLower) } -> 65
                lower.contains(queryLower) -> 45
                else -> 0
            }
        }

        // 1. Search by display name
        val likeArg = "%$query%"
        try {
            resolver.query(
                ContactsContract.Contacts.CONTENT_URI,
                arrayOf(
                    ContactsContract.Contacts._ID,
                    ContactsContract.Contacts.DISPLAY_NAME_PRIMARY,
                ),
                "${ContactsContract.Contacts.DISPLAY_NAME_PRIMARY} LIKE ?",
                arrayOf(likeArg),
                "${ContactsContract.Contacts.DISPLAY_NAME_PRIMARY} ASC",
            )?.use { cursor ->
                val idIdx = cursor.getColumnIndex(ContactsContract.Contacts._ID)
                val nameIdx = cursor.getColumnIndex(ContactsContract.Contacts.DISPLAY_NAME_PRIMARY)
                while (cursor.moveToNext() && matched.size < 40) {
                    val id = if (idIdx >= 0) cursor.getString(idIdx) else null
                    val name = if (nameIdx >= 0) cursor.getString(nameIdx) else null
                    if (id.isNullOrBlank() || name.isNullOrBlank()) continue
                    val score = scoreText(name)
                    if (score > 0) {
                        val acc = matched.getOrPut(id) { ContactAccumulator(id, name.trim()) }
                        if (score > acc.bestScore) acc.bestScore = score
                    }
                }
            }
        } catch (_: SecurityException) {
            return emptyList()
        } catch (_: Exception) {
        }

        // 2. Search by nickname (e.g. "Mom", "Dad", "Boss")
        try {
            resolver.query(
                ContactsContract.Data.CONTENT_URI,
                arrayOf(
                    ContactsContract.Data.CONTACT_ID,
                    ContactsContract.Data.DISPLAY_NAME_PRIMARY,
                    ContactsContract.CommonDataKinds.Nickname.NAME,
                ),
                "${ContactsContract.Data.MIMETYPE} = ? AND ${ContactsContract.CommonDataKinds.Nickname.NAME} LIKE ?",
                arrayOf(
                    ContactsContract.CommonDataKinds.Nickname.CONTENT_ITEM_TYPE,
                    likeArg,
                ),
                null,
            )?.use { cursor ->
                val idIdx = cursor.getColumnIndex(ContactsContract.Data.CONTACT_ID)
                val nameIdx = cursor.getColumnIndex(ContactsContract.Data.DISPLAY_NAME_PRIMARY)
                val nickIdx = cursor.getColumnIndex(ContactsContract.CommonDataKinds.Nickname.NAME)
                while (cursor.moveToNext() && matched.size < 50) {
                    val id = if (idIdx >= 0) cursor.getString(idIdx) else null
                    val name = if (nameIdx >= 0) cursor.getString(nameIdx) else null
                    val nick = if (nickIdx >= 0) cursor.getString(nickIdx) else null
                    if (id.isNullOrBlank() || nick.isNullOrBlank()) continue
                    val score = scoreText(nick) + 5 // slight boost for explicit nickname match
                    if (score > 5) {
                        val acc = matched.getOrPut(id) {
                            ContactAccumulator(id, (name ?: nick).trim())
                        }
                        acc.nickname = nick.trim()
                        if (score > acc.bestScore) acc.bestScore = score
                    }
                }
            }
        } catch (_: Exception) {
        }

        // 3. Optional digit search if query contains >= 4 digits
        if (queryDigits.length >= 4) {
            try {
                resolver.query(
                    ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
                    arrayOf(
                        ContactsContract.CommonDataKinds.Phone.CONTACT_ID,
                        ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME_PRIMARY,
                        ContactsContract.CommonDataKinds.Phone.NUMBER,
                    ),
                    "${ContactsContract.CommonDataKinds.Phone.NUMBER} LIKE ?",
                    arrayOf("%$queryDigits%"),
                    null,
                )?.use { cursor ->
                    val idIdx = cursor.getColumnIndex(ContactsContract.CommonDataKinds.Phone.CONTACT_ID)
                    val nameIdx = cursor.getColumnIndex(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME_PRIMARY)
                    while (cursor.moveToNext() && matched.size < 50) {
                        val id = if (idIdx >= 0) cursor.getString(idIdx) else null
                        val name = if (nameIdx >= 0) cursor.getString(nameIdx) else null
                        if (id.isNullOrBlank()) continue
                        val acc = matched.getOrPut(id) {
                            ContactAccumulator(id, (name ?: query).trim())
                        }
                        if (70 > acc.bestScore) acc.bestScore = 70
                    }
                }
            } catch (_: Exception) {
            }
        }

        if (matched.isEmpty()) return emptyList()

        // Sort by best match score, then alphabetically, and hydrate only the top candidates.
        val topCandidates = matched.values
            .sortedWith(compareByDescending<ContactAccumulator> { it.bestScore }.thenBy { it.name.lowercase() })
            .take(cappedLimit)

        for (acc in topCandidates) {
            // Hydrate phone numbers
            try {
                resolver.query(
                    ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
                    arrayOf(
                        ContactsContract.CommonDataKinds.Phone.NUMBER,
                        ContactsContract.CommonDataKinds.Phone.TYPE,
                        ContactsContract.CommonDataKinds.Phone.LABEL,
                    ),
                    "${ContactsContract.CommonDataKinds.Phone.CONTACT_ID} = ?",
                    arrayOf(acc.id),
                    null,
                )?.use { cursor ->
                    val numIdx = cursor.getColumnIndex(ContactsContract.CommonDataKinds.Phone.NUMBER)
                    val typeIdx = cursor.getColumnIndex(ContactsContract.CommonDataKinds.Phone.TYPE)
                    val labelIdx = cursor.getColumnIndex(ContactsContract.CommonDataKinds.Phone.LABEL)
                    while (cursor.moveToNext()) {
                        val rawNum = if (numIdx >= 0) cursor.getString(numIdx)?.trim() else null
                        if (rawNum.isNullOrBlank()) continue
                        val dedupeKey = rawNum.filter { it.isDigit() || it == '+' }
                        if (dedupeKey.isEmpty() || acc.phones.containsKey(dedupeKey)) continue
                        val type = if (typeIdx >= 0) cursor.getInt(typeIdx) else ContactsContract.CommonDataKinds.Phone.TYPE_MOBILE
                        val customLabel = if (labelIdx >= 0) cursor.getString(labelIdx) else null
                        val label = ContactsContract.CommonDataKinds.Phone.getTypeLabel(
                            context.resources,
                            type,
                            customLabel,
                        ).toString()
                        acc.phones[dedupeKey] = "$rawNum|$label"
                    }
                }
            } catch (_: Exception) {
            }

            // Hydrate emails
            try {
                resolver.query(
                    ContactsContract.CommonDataKinds.Email.CONTENT_URI,
                    arrayOf(
                        ContactsContract.CommonDataKinds.Email.ADDRESS,
                        ContactsContract.CommonDataKinds.Email.TYPE,
                        ContactsContract.CommonDataKinds.Email.LABEL,
                    ),
                    "${ContactsContract.CommonDataKinds.Email.CONTACT_ID} = ?",
                    arrayOf(acc.id),
                    null,
                )?.use { cursor ->
                    val addrIdx = cursor.getColumnIndex(ContactsContract.CommonDataKinds.Email.ADDRESS)
                    val typeIdx = cursor.getColumnIndex(ContactsContract.CommonDataKinds.Email.TYPE)
                    val labelIdx = cursor.getColumnIndex(ContactsContract.CommonDataKinds.Email.LABEL)
                    while (cursor.moveToNext()) {
                        val rawEmail = if (addrIdx >= 0) cursor.getString(addrIdx)?.trim() else null
                        if (rawEmail.isNullOrBlank() || !rawEmail.contains("@")) continue
                        val dedupeKey = rawEmail.lowercase()
                        if (acc.emails.containsKey(dedupeKey)) continue
                        val type = if (typeIdx >= 0) cursor.getInt(typeIdx) else ContactsContract.CommonDataKinds.Email.TYPE_HOME
                        val customLabel = if (labelIdx >= 0) cursor.getString(labelIdx) else null
                        val label = ContactsContract.CommonDataKinds.Email.getTypeLabel(
                            context.resources,
                            type,
                            customLabel,
                        ).toString()
                        acc.emails[dedupeKey] = "$rawEmail|$label"
                    }
                }
            } catch (_: Exception) {
            }
        }

        return topCandidates.map { acc ->
            val phoneList = acc.phones.values.map { packed ->
                val parts = packed.split("|", limit = 2)
                mapOf(
                    "number" to parts[0],
                    "label" to (parts.getOrNull(1) ?: "Phone"),
                )
            }
            val emailList = acc.emails.values.map { packed ->
                val parts = packed.split("|", limit = 2)
                mapOf(
                    "address" to parts[0],
                    "label" to (parts.getOrNull(1) ?: "Email"),
                )
            }
            buildMap<String, Any> {
                put("id", acc.id)
                put("name", acc.name)
                if (acc.nickname.isNotEmpty()) put("nickname", acc.nickname)
                put("phones", phoneList)
                put("emails", emailList)
            }
        }
    }
}
