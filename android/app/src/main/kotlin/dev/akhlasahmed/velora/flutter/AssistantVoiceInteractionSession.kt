package dev.akhlasahmed.velora.flutter

import android.content.Context
import android.content.res.Configuration
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorFilter
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.Rect
import android.graphics.Typeface
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.Drawable
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.provider.Settings
import android.service.voice.VoiceInteractionSession
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.view.animation.DecelerateInterpolator
import android.widget.Button
import android.widget.FrameLayout
import android.widget.ImageButton
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

class AssistantVoiceInteractionSession(private val ctx: Context) : VoiceInteractionSession(ctx) {
    private var invocationId: String? = null
    private var lockedPromptActive = false

    private var rootContainer: FrameLayout? = null
    private var cardView: LinearLayout? = null
    private var statusDot: View? = null
    private var personaText: TextView? = null
    private var statusText: TextView? = null
    private var activityBarTrack: FrameLayout? = null
    private var activityBarFill: View? = null
    private var captionScroll: ScrollView? = null
    private var userCaptionText: TextView? = null
    private var modelCaptionText: TextView? = null
    private var errorText: TextView? = null
    private var actionButton: Button? = null
    private var muteButton: Button? = null
    private var endButton: Button? = null
    private var expandButton: ImageButton? = null
    private var hideButton: ImageButton? = null
    private var controlsRow: LinearLayout? = null

    private val cardRect = Rect()
    private val locationTmp = IntArray(2)

    private data class Palette(
        val surface: Int,
        val inset: Int,
        val border: Int,
        val text: Int,
        val muted: Int,
        val accent: Int,
        val accentSurface: Int,
        val primary: Int,
        val secondary: Int,
        val danger: Int,
        val dangerSurface: Int,
        val success: Int,
    )

    private fun palette(): Palette {
        val dark = (ctx.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
            Configuration.UI_MODE_NIGHT_YES
        return if (dark) {
            Palette(
                surface = Color.parseColor("#EE0F1322"),
                inset = Color.parseColor("#1A2036"),
                border = Color.parseColor("#2B3550"),
                text = Color.WHITE,
                muted = Color.parseColor("#9CAAC0"),
                accent = Color.parseColor("#A5B4FC"),
                accentSurface = Color.parseColor("#242952"),
                primary = Color.parseColor("#6366F1"),
                secondary = Color.parseColor("#38BDF8"),
                danger = Color.parseColor("#FCA5A5"),
                dangerSurface = Color.parseColor("#3B1620"),
                success = Color.parseColor("#34D399"),
            )
        } else {
            Palette(
                surface = Color.parseColor("#F7FFFFFF"),
                inset = Color.parseColor("#F1F5F9"),
                border = Color.parseColor("#D5DEE9"),
                text = Color.parseColor("#171B2C"),
                muted = Color.parseColor("#53627A"),
                accent = Color.parseColor("#4338CA"),
                accentSurface = Color.parseColor("#EEF0FF"),
                primary = Color.parseColor("#4F46E5"),
                secondary = Color.parseColor("#0284C7"),
                danger = Color.parseColor("#B91C1C"),
                dangerSurface = Color.parseColor("#FEE2E2"),
                success = Color.parseColor("#059669"),
            )
        }
    }

    private fun dp(value: Int): Int = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP,
        value.toFloat(),
        ctx.resources.displayMetrics,
    ).toInt()

    private fun roundedBg(
        fill: Int,
        radiusDp: Int,
        strokeColor: Int? = null,
        strokeDp: Int = 1,
    ): GradientDrawable {
        return GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = dp(radiusDp).toFloat()
            setColor(fill)
            if (strokeColor != null) {
                setStroke(dp(strokeDp), strokeColor)
            }
        }
    }

    private fun gradientBarBg(primary: Int, secondary: Int, radiusDp: Int): GradientDrawable {
        return GradientDrawable(
            GradientDrawable.Orientation.LEFT_RIGHT,
            intArrayOf(primary, secondary),
        ).apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = dp(radiusDp).toFloat()
        }
    }

    private fun isReducedMotion(): Boolean {
        return try {
            Settings.Global.getFloat(
                ctx.contentResolver,
                Settings.Global.ANIMATOR_DURATION_SCALE,
                1f,
            ) == 0f
        } catch (_: Exception) {
            false
        }
    }

    private fun configureFloatingWindow() {
        val win = window?.window ?: return
        win.setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
        win.clearFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND)
        win.addFlags(WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL)
    }

    override fun onComputeInsets(outInsets: Insets) {
        super.onComputeInsets(outInsets)
        val card = cardView
        if (card != null && card.visibility == View.VISIBLE && card.width > 0 && card.height > 0) {
            card.getLocationInWindow(locationTmp)
            cardRect.set(
                locationTmp[0],
                locationTmp[1],
                locationTmp[0] + card.width,
                locationTmp[1] + card.height,
            )
            outInsets.touchableInsets = Insets.TOUCHABLE_INSETS_REGION
            outInsets.touchableRegion.set(cardRect)
        } else {
            outInsets.touchableInsets = Insets.TOUCHABLE_INSETS_CONTENT
        }
    }

    override fun onCreateContentView(): View {
        configureFloatingWindow()
        val p = palette()

        val root = FrameLayout(ctx).apply {
            layoutParams = ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            )
            setPadding(dp(14), dp(8), dp(14), dp(18))
            clipChildren = false
            clipToPadding = false
        }

        val card = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            background = roundedBg(p.surface, 28, p.border, 1)
            setPadding(dp(18), dp(14), dp(18), dp(14))
            elevation = dp(14).toFloat()
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM,
            )
        }

        // Top bar: glowing status dot + persona & live status + compact Expand/Hide icon buttons
        val headerRow = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }

        val dot = View(ctx).apply {
            background = roundedBg(p.accent, 99)
            layoutParams = LinearLayout.LayoutParams(dp(10), dp(10)).apply {
                marginEnd = dp(10)
            }
        }
        statusDot = dot
        headerRow.addView(dot)

        val titleCol = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }

        val persona = TextView(ctx).apply {
            text = "Velora"
            setTextColor(p.text)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 15.5f)
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        }
        personaText = persona

        val status = TextView(ctx).apply {
            text = "Connecting…"
            setTextColor(p.muted)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        }
        statusText = status

        titleCol.addView(persona)
        titleCol.addView(status)
        headerRow.addView(titleCol)

        val expandBtn = createIconButton(
            drawable = ExpandIconDrawable(p.text, dp(16)),
            fill = p.inset,
            border = p.border,
            description = "Expand into Velora",
        ) {
            AssistantCoordinator.openMainApp(ctx, "/home")
            hide()
            finish()
        }
        expandButton = expandBtn
        headerRow.addView(
            expandBtn,
            LinearLayout.LayoutParams(dp(38), dp(38)).apply { marginEnd = dp(8) },
        )

        val hideBtn = createIconButton(
            drawable = CloseIconDrawable(p.muted, dp(15)),
            fill = p.inset,
            border = p.border,
            description = "Hide assistant panel and continue in background",
        ) {
            hide()
        }
        hideButton = hideBtn
        headerRow.addView(hideBtn, LinearLayout.LayoutParams(dp(38), dp(38)))

        card.addView(headerRow)

        // Sleek glowing audio activity bar
        val barTrack = FrameLayout(ctx).apply {
            background = roundedBg(p.inset, 99)
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                dp(4),
            ).apply {
                topMargin = dp(12)
                bottomMargin = dp(10)
            }
        }
        val barFill = View(ctx).apply {
            background = gradientBarBg(p.primary, p.secondary, 99)
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            )
            pivotX = 0f
            scaleX = 0.08f
        }
        barTrack.addView(barFill)
        activityBarTrack = barTrack
        activityBarFill = barFill
        card.addView(barTrack)

        // Compact scrollable captions area
        val scroll = ScrollView(ctx).apply {
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply {
                bottomMargin = dp(12)
            }
            isVerticalScrollBarEnabled = true
        }
        val captionCol = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
        }

        val userTv = TextView(ctx).apply {
            setTextColor(p.muted)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            maxLines = 2
            ellipsize = TextUtils.TruncateAt.END
            visibility = View.GONE
            setPadding(0, 0, 0, dp(4))
        }
        userCaptionText = userTv

        val modelTv = TextView(ctx).apply {
            setTextColor(p.text)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14.5f)
            setLineSpacing(0f, 1.2f)
            maxLines = 4
            ellipsize = TextUtils.TruncateAt.END
            text = "Listening…"
        }
        modelCaptionText = modelTv

        val errTv = TextView(ctx).apply {
            setTextColor(p.danger)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            visibility = View.GONE
            setPadding(0, dp(4), 0, 0)
        }
        errorText = errTv

        captionCol.addView(userTv)
        captionCol.addView(modelTv)
        captionCol.addView(errTv)
        scroll.addView(captionCol)
        captionScroll = scroll
        card.addView(scroll)

        // Optional actionable setup button
        val actionBtn = createPillButton("Open Settings", p.primary, Color.WHITE, null).apply {
            visibility = View.GONE
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply {
                bottomMargin = dp(8)
            }
        }
        actionButton = actionBtn
        card.addView(actionBtn)

        // Bottom controls: Mute & End
        val bottomRow = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val muteBtn = createPillButton("Mute", p.inset, p.text, p.border).apply {
            contentDescription = "Mute microphone"
            setOnClickListener {
                AssistantCoordinator.toggleMute(invocationId)
            }
        }
        muteButton = muteBtn

        val endBtn = createPillButton("End", p.dangerSurface, p.danger, null).apply {
            contentDescription = "End assistant session"
            setOnClickListener {
                AssistantCoordinator.endAssistantSession(invocationId)
                hide()
                finish()
            }
        }
        endButton = endBtn

        bottomRow.addView(
            muteBtn,
            LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginEnd = dp(10)
            },
        )
        bottomRow.addView(
            endBtn,
            LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f),
        )
        controlsRow = bottomRow
        card.addView(bottomRow)

        cardView = card
        root.addView(card)
        rootContainer = root
        return root
    }

    private fun createIconButton(
        drawable: Drawable,
        fill: Int,
        border: Int,
        description: String,
        onClick: () -> Unit,
    ): ImageButton {
        return ImageButton(ctx).apply {
            setImageDrawable(drawable)
            background = roundedBg(fill, 99, border, 1)
            contentDescription = description
            scaleType = android.widget.ImageView.ScaleType.CENTER
            setOnClickListener { onClick() }
        }
    }

    private fun createPillButton(label: String, fill: Int, textColor: Int, border: Int?): Button {
        return Button(ctx).apply {
            text = label
            isAllCaps = false
            setTextColor(textColor)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13.5f)
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            background = roundedBg(fill, 99, border, 1)
            setPadding(dp(14), dp(8), dp(14), dp(8))
            minHeight = dp(42)
            minimumHeight = dp(42)
        }
    }

    override fun onShow(args: Bundle?, showFlags: Int) {
        super.onShow(args, showFlags)
        configureFloatingWindow()
        animateEntrance()

        val id = AssistantCoordinator.newInvocationId()
        invocationId = id

        if (AssistantCoordinator.isDeviceLocked(ctx)) {
            lockedPromptActive = true
            renderLockedState()
            return
        }

        lockedPromptActive = false
        AssistantCoordinator.setSessionListener { state ->
            renderState(state)
        }
        AssistantCoordinator.invokeAssistant(ctx, id)
    }

    private fun animateEntrance() {
        val card = cardView ?: return
        if (isReducedMotion()) {
            card.alpha = 1f
            card.translationY = 0f
            card.scaleX = 1f
            card.scaleY = 1f
            return
        }
        card.alpha = 0f
        card.translationY = dp(40).toFloat()
        card.scaleX = 0.96f
        card.scaleY = 0.96f
        card.animate()
            .alpha(1f)
            .translationY(0f)
            .scaleX(1f)
            .scaleY(1f)
            .setDuration(260)
            .setInterpolator(DecelerateInterpolator(2.0f))
            .start()
    }

    override fun onHide() {
        AssistantCoordinator.setSessionListener(null)
        super.onHide()
    }

    override fun onDestroy() {
        AssistantCoordinator.setSessionListener(null)
        super.onDestroy()
    }

    private fun renderLockedState() {
        val p = palette()
        personaText?.text = "Velora Assistant"
        statusText?.text = "Device locked"
        statusDot?.background = roundedBg(p.muted, 99)
        activityBarTrack?.visibility = View.GONE
        userCaptionText?.visibility = View.GONE
        modelCaptionText?.text = "Unlock your phone to start a new voice session."
        errorText?.visibility = View.GONE
        controlsRow?.visibility = View.GONE
        actionButton?.apply {
            visibility = View.VISIBLE
            text = "Close"
            contentDescription = "Close assistant panel"
            setOnClickListener {
                hide()
                finish()
            }
        }
    }

    private fun renderState(state: AssistantPanelState) {
        if (lockedPromptActive) return
        val p = palette()

        personaText?.text = state.personaName
        val statusLabel = when {
            state.callState == "error" -> "Action needed"
            state.muted -> "Muted"
            state.callState == "connecting" -> "Connecting…"
            state.callState == "connected" -> "Connected"
            state.callState == "listening" -> "Listening"
            state.callState == "thinking" -> "Thinking…"
            state.callState == "speaking" -> "Speaking"
            state.callState == "disconnected" -> "Ended"
            else -> "Ready"
        }
        statusText?.text = statusLabel

        val dotColor = when {
            state.callState == "error" -> p.danger
            state.muted -> p.muted
            state.callState == "speaking" || state.callState == "listening" -> p.success
            else -> p.accent
        }
        statusDot?.background = roundedBg(dotColor, 99)

        activityBarTrack?.visibility = if (state.callState == "error") View.GONE else View.VISIBLE
        val targetScale = when {
            state.muted -> 0.04f
            state.audioLevel > 0.02 -> state.audioLevel.toFloat().coerceIn(0.08f, 1.0f)
            state.callState == "connecting" || state.callState == "thinking" -> 0.30f
            else -> 0.10f
        }
        if (isReducedMotion()) {
            activityBarFill?.scaleX = targetScale
        } else {
            activityBarFill?.animate()?.scaleX(targetScale)?.setDuration(85)?.start()
        }

        if (state.userCaption.isNotBlank()) {
            userCaptionText?.visibility = View.VISIBLE
            userCaptionText?.text = state.userCaption
        } else {
            userCaptionText?.visibility = View.GONE
        }

        if (state.modelCaption.isNotBlank()) {
            modelCaptionText?.visibility = View.VISIBLE
            modelCaptionText?.text = state.modelCaption
        } else if (state.error == null) {
            modelCaptionText?.visibility = View.VISIBLE
            modelCaptionText?.text = when (state.callState) {
                "connecting" -> "Starting ${state.personaName}…"
                "muted" -> "Microphone muted"
                else -> "Speak whenever you're ready…"
            }
        } else {
            modelCaptionText?.visibility = View.GONE
        }

        if (!state.error.isNullOrBlank()) {
            errorText?.visibility = View.VISIBLE
            errorText?.text = state.error
        } else {
            errorText?.visibility = View.GONE
        }

        if (!state.actionLabel.isNullOrBlank()) {
            actionButton?.visibility = View.VISIBLE
            actionButton?.text = state.actionLabel
            actionButton?.contentDescription = state.actionLabel
            actionButton?.setOnClickListener {
                val route = when (state.actionType) {
                    "apiKey" -> "/settings/api-key"
                    "micPermission", "notifications", "assistantSettings" -> "/settings/assistant"
                    else -> "/settings"
                }
                AssistantCoordinator.openMainApp(ctx, route)
                hide()
                finish()
            }
        } else {
            actionButton?.visibility = View.GONE
        }

        controlsRow?.visibility = View.VISIBLE
        muteButton?.apply {
            text = if (state.muted) "Unmute" else "Mute"
            contentDescription = if (state.muted) "Unmute microphone" else "Mute microphone"
            background = roundedBg(
                if (state.muted) p.accentSurface else p.inset,
                99,
                if (state.muted) p.accent else p.border,
                1,
            )
            setTextColor(if (state.muted) p.accent else p.text)
        }
    }

    private class ExpandIconDrawable(color: Int, private val sizePx: Int) : Drawable() {
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            style = Paint.Style.STROKE
            strokeWidth = sizePx * 0.13f
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }

        override fun getIntrinsicWidth(): Int = sizePx
        override fun getIntrinsicHeight(): Int = sizePx

        override fun draw(canvas: Canvas) {
            val w = bounds.width().toFloat()
            val h = bounds.height().toFloat()
            val pad = w * 0.18f
            val path = Path().apply {
                moveTo(w * 0.55f, pad)
                lineTo(w - pad, pad)
                lineTo(w - pad, h * 0.45f)
                moveTo(w - pad, pad)
                lineTo(w * 0.42f, h * 0.58f)
                moveTo(pad, h * 0.55f)
                lineTo(pad, h - pad)
                lineTo(w * 0.45f, h - pad)
            }
            canvas.drawPath(path, paint)
        }

        override fun setAlpha(alpha: Int) {
            paint.alpha = alpha
        }

        override fun setColorFilter(colorFilter: ColorFilter?) {
            paint.colorFilter = colorFilter
        }

        @Deprecated("Deprecated in Java")
        override fun getOpacity(): Int = PixelFormat.TRANSLUCENT
    }

    private class CloseIconDrawable(color: Int, private val sizePx: Int) : Drawable() {
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            style = Paint.Style.STROKE
            strokeWidth = sizePx * 0.14f
            strokeCap = Paint.Cap.ROUND
        }

        override fun getIntrinsicWidth(): Int = sizePx
        override fun getIntrinsicHeight(): Int = sizePx

        override fun draw(canvas: Canvas) {
            val w = bounds.width().toFloat()
            val h = bounds.height().toFloat()
            val pad = w * 0.2f
            canvas.drawLine(pad, pad, w - pad, h - pad, paint)
            canvas.drawLine(w - pad, pad, pad, h - pad, paint)
        }

        override fun setAlpha(alpha: Int) {
            paint.alpha = alpha
        }

        override fun setColorFilter(colorFilter: ColorFilter?) {
            paint.colorFilter = colorFilter
        }

        @Deprecated("Deprecated in Java")
        override fun getOpacity(): Int = PixelFormat.TRANSLUCENT
    }
}
