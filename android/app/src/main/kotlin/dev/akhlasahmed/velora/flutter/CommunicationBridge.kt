package dev.akhlasahmed.velora.flutter

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.telephony.TelephonyManager
import java.util.Locale

/**
 * 100% Google Play–compliant native communication handoff bridge.
 *
 * Never uses restricted CALL_PHONE or SEND_SMS permissions. Always opens the
 * user's native Phone, WhatsApp, SMS, or Email app pre-filled so the user
 * retains final physical control to tap Call or Send.
 */
object CommunicationBridge {
    private const val PKG_WHATSAPP = "com.whatsapp"
    private const val PKG_WHATSAPP_BUSINESS = "com.whatsapp.w4b"

    private val ISO_TO_DIAL_CODE = mapOf(
        "PK" to "92",
        "US" to "1",
        "CA" to "1",
        "GB" to "44",
        "IN" to "91",
        "AE" to "971",
        "SA" to "966",
        "QA" to "974",
        "KW" to "965",
        "OM" to "968",
        "BH" to "973",
        "AU" to "61",
        "NZ" to "64",
        "DE" to "49",
        "FR" to "33",
        "IT" to "39",
        "ES" to "34",
        "NL" to "31",
        "SE" to "46",
        "NO" to "47",
        "CH" to "41",
        "TR" to "90",
        "MY" to "60",
        "SG" to "65",
        "ID" to "62",
        "BD" to "880",
        "AF" to "93",
        "IR" to "98",
        "EG" to "20",
        "NG" to "234",
        "ZA" to "27",
        "JP" to "81",
        "KR" to "82",
        "CN" to "86",
        "BR" to "55",
        "MX" to "52",
    )

    fun isWhatsAppInstalled(context: Context): Boolean {
        return installedWhatsAppPackage(context) != null
    }

    private fun installedWhatsAppPackage(context: Context): String? {
        val pm = context.packageManager
        for (pkg in listOf(PKG_WHATSAPP, PKG_WHATSAPP_BUSINESS)) {
            try {
                pm.getPackageInfo(pkg, 0)
                return pkg
            } catch (_: PackageManager.NameNotFoundException) {
            } catch (_: Exception) {
            }
        }
        return null
    }

    private fun sanitizeDialableNumber(raw: String): String {
        val trimmed = raw.trim()
        val sb = StringBuilder()
        for (ch in trimmed) {
            if (ch.isDigit() || (ch == '+' && sb.isEmpty()) || ch == '*' || ch == '#') {
                sb.append(ch)
            }
        }
        return sb.toString()
    }

    private fun detectCountryDialCode(context: Context): String {
        try {
            val tm = context.getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager
            val simIso = tm?.simCountryIso?.uppercase(Locale.US)?.trim()
            if (!simIso.isNullOrEmpty() && ISO_TO_DIAL_CODE.containsKey(simIso)) {
                return ISO_TO_DIAL_CODE[simIso]!!
            }
            val netIso = tm?.networkCountryIso?.uppercase(Locale.US)?.trim()
            if (!netIso.isNullOrEmpty() && ISO_TO_DIAL_CODE.containsKey(netIso)) {
                return ISO_TO_DIAL_CODE[netIso]!!
            }
        } catch (_: Exception) {
        }
        val localeIso = Locale.getDefault().country.uppercase(Locale.US).trim()
        return ISO_TO_DIAL_CODE[localeIso] ?: ""
    }

    /**
     * Normalizes a phone number into international digits (no '+' or spaces) for wa.me.
     */
    private fun normalizeWhatsAppDigits(context: Context, raw: String): String {
        val trimmed = raw.trim()
        val digitsOnly = trimmed.filter { it.isDigit() }
        if (digitsOnly.isEmpty()) return ""
        return when {
            trimmed.startsWith("+") -> digitsOnly
            trimmed.startsWith("00") && digitsOnly.length > 4 -> digitsOnly.substring(2)
            digitsOnly.startsWith("0") -> {
                val cc = detectCountryDialCode(context)
                if (cc.isNotEmpty()) cc + digitsOnly.dropWhile { it == '0' } else digitsOnly
            }
            else -> digitsOnly
        }
    }

    private fun launchIntent(context: Context, activity: Activity?, intent: Intent): Boolean {
        return try {
            if (activity != null && !activity.isFinishing && !activity.isDestroyed) {
                activity.startActivity(intent)
            } else {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                context.applicationContext.startActivity(intent)
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    fun openDialer(
        context: Context,
        activity: Activity?,
        phoneNumber: String,
    ): Map<String, Any> {
        val clean = sanitizeDialableNumber(phoneNumber)
        if (clean.length < 3) {
            return mapOf(
                "ok" to false,
                "errorCode" to "INVALID_PHONE",
                "message" to "Please provide a valid phone number.",
            )
        }
        val intent = Intent(Intent.ACTION_DIAL, Uri.parse("tel:${Uri.encode(clean)}"))
        val launched = launchIntent(context, activity, intent)
        return if (launched) {
            mapOf(
                "ok" to true,
                "number" to clean,
                "message" to "Opened Phone dialer with $clean ready to call.",
            )
        } else {
            mapOf(
                "ok" to false,
                "errorCode" to "NO_DIALER_APP",
                "message" to "No Phone dialer app was found on this device.",
            )
        }
    }

    fun composeSms(
        context: Context,
        activity: Activity?,
        phoneNumber: String,
        message: String,
    ): Map<String, Any> {
        val clean = sanitizeDialableNumber(phoneNumber)
        if (clean.length < 3) {
            return mapOf(
                "ok" to false,
                "errorCode" to "INVALID_PHONE",
                "message" to "Please provide a valid recipient phone number.",
            )
        }
        val intent = Intent(Intent.ACTION_SENDTO, Uri.parse("smsto:${Uri.encode(clean)}")).apply {
            putExtra("sms_body", message)
        }
        val launched = launchIntent(context, activity, intent)
        return if (launched) {
            mapOf(
                "ok" to true,
                "number" to clean,
                "message" to "Opened Messages with your SMS drafted to $clean.",
            )
        } else {
            mapOf(
                "ok" to false,
                "errorCode" to "NO_SMS_APP",
                "message" to "No SMS messaging app was found on this device.",
            )
        }
    }

    fun composeWhatsApp(
        context: Context,
        activity: Activity?,
        phoneNumber: String,
        message: String,
    ): Map<String, Any> {
        val waDigits = normalizeWhatsAppDigits(context, phoneNumber)
        if (waDigits.length < 7) {
            return mapOf(
                "ok" to false,
                "errorCode" to "INVALID_PHONE",
                "message" to "Please provide a valid phone number with country code for WhatsApp.",
            )
        }
        val uriBuilder = StringBuilder("https://wa.me/$waDigits")
        if (message.isNotBlank()) {
            uriBuilder.append("?text=").append(Uri.encode(message))
        }
        val uri = Uri.parse(uriBuilder.toString())
        val waPkg = installedWhatsAppPackage(context)
        val intent = Intent(Intent.ACTION_VIEW, uri).apply {
            if (waPkg != null) setPackage(waPkg)
        }
        val launched = launchIntent(context, activity, intent) ||
            (waPkg != null && launchIntent(context, activity, Intent(Intent.ACTION_VIEW, uri)))
        return if (launched) {
            mapOf(
                "ok" to true,
                "number" to waDigits,
                "appInstalled" to (waPkg != null),
                "message" to "Opened WhatsApp with your message ready to send.",
            )
        } else {
            mapOf(
                "ok" to false,
                "errorCode" to "WHATSAPP_UNAVAILABLE",
                "message" to "WhatsApp could not be opened on this device.",
            )
        }
    }

    fun composeEmail(
        context: Context,
        activity: Activity?,
        to: String,
        subject: String,
        body: String,
    ): Map<String, Any> {
        val cleanTo = to.trim()
        if (cleanTo.isEmpty() || !cleanTo.contains("@")) {
            return mapOf(
                "ok" to false,
                "errorCode" to "INVALID_EMAIL",
                "message" to "Please provide a valid recipient email address.",
            )
        }
        val mailtoUri = Uri.parse(
            "mailto:${Uri.encode(cleanTo)}?subject=${Uri.encode(subject)}&body=${Uri.encode(body)}",
        )
        val intent = Intent(Intent.ACTION_SENDTO, mailtoUri).apply {
            putExtra(Intent.EXTRA_EMAIL, arrayOf(cleanTo))
            putExtra(Intent.EXTRA_SUBJECT, subject)
            putExtra(Intent.EXTRA_TEXT, body)
        }
        val launched = launchIntent(context, activity, intent)
        return if (launched) {
            mapOf(
                "ok" to true,
                "to" to cleanTo,
                "message" to "Opened your Email app with the draft to $cleanTo ready to send.",
            )
        } else {
            mapOf(
                "ok" to false,
                "errorCode" to "NO_EMAIL_APP",
                "message" to "No Email app was found on this device.",
            )
        }
    }
}
