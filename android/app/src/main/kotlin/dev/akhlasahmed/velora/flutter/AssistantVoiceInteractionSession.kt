package dev.akhlasahmed.velora.flutter

import android.content.Context
import android.content.res.Configuration
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorFilter
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.RadialGradient
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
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
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

class AssistantVoiceInteractionSession(private val ctx: Context) : VoiceInteractionSession(ctx) {
    private var invocationId: String? = null
    private var lockedPromptActive = false

    private var cardView: LinearLayout? = null
    private var orbView: VeloraMiniOrbView? = null
    private var personaText: TextView? = null
    private var statusText: TextView? = null
    private var captionScroll: ScrollView? = null
    private var userCaptionText: TextView? = null
    private var modelCaptionText: TextView? = null
    private var errorText: TextView? = null
    private var actionButton: Button? = null
    private var muteButton: ImageButton? = null
    private var expandButton: ImageButton? = null
    private var hideButton: ImageButton? = null
    private var endButton: ImageButton? = null

    private val cardRect = Rect()
    private val locationTmp = IntArray(2)

    private data class Palette(
        val surface: Int,
        val subtleFill: Int,
        val border: Int,
        val text: Int,
        val muted: Int,
        val accent: Int,
        val accentSurface: Int,
        val primary: Int,
        val danger: Int,
        val dangerSurface: Int,
    )

    private fun palette(): Palette {
        val dark = (ctx.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
            Configuration.UI_MODE_NIGHT_YES
        return if (dark) {
            Palette(
                surface = Color.parseColor("#F00D0D14"),
                subtleFill = Color.parseColor("#18FFFFFF"),
                border = Color.parseColor("#2A2A3E"),
                text = Color.WHITE,
                muted = Color.parseColor("#9E9EB8"),
                accent = Color.parseColor("#A5B4FC"),
                accentSurface = Color.parseColor("#266C63FF"),
                primary = Color.parseColor("#6C63FF"),
                danger = Color.parseColor("#FCA5A5"),
                dangerSurface = Color.parseColor("#28FF5252"),
            )
        } else {
            Palette(
                surface = Color.parseColor("#F7FFFFFF"),
                subtleFill = Color.parseColor("#0D171B2C"),
                border = Color.parseColor("#E0E0E8"),
                text = Color.parseColor("#1A1A2E"),
                muted = Color.parseColor("#6B6B80"),
                accent = Color.parseColor("#4338CA"),
                accentSurface = Color.parseColor("#1F6C63FF"),
                primary = Color.parseColor("#6C63FF"),
                danger = Color.parseColor("#B91C1C"),
                dangerSurface = Color.parseColor("#1FB91C1C"),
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
            setPadding(dp(16), dp(8), dp(16), dp(20))
            clipChildren = false
            clipToPadding = false
        }

        val card = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            background = roundedBg(p.surface, 26, p.border, 1)
            setPadding(dp(16), dp(14), dp(14), dp(14))
            elevation = dp(16).toFloat()
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM,
            )
        }

        // Single clean header row: Mini-Orb + Persona/Status + compact action icons
        val headerRow = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }

        val orb = VeloraMiniOrbView(ctx).apply {
            layoutParams = LinearLayout.LayoutParams(dp(40), dp(40)).apply {
                marginEnd = dp(12)
            }
        }
        orbView = orb
        headerRow.addView(orb)

        val titleCol = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }

        val persona = TextView(ctx).apply {
            text = "Companion"
            setTextColor(p.text)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f)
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

        val muteBtn = createIconButton(
            drawable = MicIconDrawable(p.text, dp(17), muted = false),
            fill = p.subtleFill,
            description = "Mute microphone",
        ) {
            AssistantCoordinator.toggleMute(invocationId)
        }
        muteButton = muteBtn
        headerRow.addView(
            muteBtn,
            LinearLayout.LayoutParams(dp(36), dp(36)).apply { marginEnd = dp(6) },
        )

        val expandBtn = createIconButton(
            drawable = ExpandIconDrawable(p.muted, dp(15)),
            fill = Color.TRANSPARENT,
            description = "Expand into Velora",
        ) {
            AssistantCoordinator.openMainApp(ctx, "/home")
            hide()
            finish()
        }
        expandButton = expandBtn
        headerRow.addView(
            expandBtn,
            LinearLayout.LayoutParams(dp(36), dp(36)).apply { marginEnd = dp(4) },
        )

        val hideBtn = createIconButton(
            drawable = ChevronDownIconDrawable(p.muted, dp(16)),
            fill = Color.TRANSPARENT,
            description = "Hide assistant panel and continue in background",
        ) {
            hide()
        }
        hideButton = hideBtn
        headerRow.addView(
            hideBtn,
            LinearLayout.LayoutParams(dp(36), dp(36)).apply { marginEnd = dp(4) },
        )

        val endBtn = createIconButton(
            drawable = CloseIconDrawable(p.danger, dp(14)),
            fill = p.dangerSurface,
            description = "End assistant session",
        ) {
            AssistantCoordinator.endAssistantSession(invocationId)
            hide()
            finish()
        }
        endButton = endBtn
        headerRow.addView(endBtn, LinearLayout.LayoutParams(dp(36), dp(36)))

        card.addView(headerRow)

        // Caption area (hidden when empty so card stays ultra-compact)
        val scroll = ScrollView(ctx).apply {
            visibility = View.GONE
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply {
                topMargin = dp(10)
            }
            isVerticalScrollBarEnabled = false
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
            setPadding(0, 0, 0, dp(3))
        }
        userCaptionText = userTv

        val modelTv = TextView(ctx).apply {
            setTextColor(p.text)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14.5f)
            setLineSpacing(0f, 1.25f)
            maxLines = 4
            ellipsize = TextUtils.TruncateAt.END
            visibility = View.GONE
        }
        modelCaptionText = modelTv

        val errTv = TextView(ctx).apply {
            setTextColor(p.danger)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            visibility = View.GONE
            setPadding(0, dp(2), 0, 0)
        }
        errorText = errTv

        captionCol.addView(userTv)
        captionCol.addView(modelTv)
        captionCol.addView(errTv)
        scroll.addView(captionCol)
        captionScroll = scroll
        card.addView(scroll)

        // Optional actionable setup button (shown only on error / lock screen)
        val actionBtn = Button(ctx).apply {
            text = "Open Settings"
            isAllCaps = false
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13.5f)
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            background = roundedBg(p.primary, 99)
            setPadding(dp(16), dp(8), dp(16), dp(8))
            minHeight = dp(40)
            minimumHeight = dp(40)
            visibility = View.GONE
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply {
                topMargin = dp(10)
            }
        }
        actionButton = actionBtn
        card.addView(actionBtn)

        cardView = card
        root.addView(card)
        return root
    }

    private fun createIconButton(
        drawable: Drawable,
        fill: Int,
        description: String,
        onClick: () -> Unit,
    ): ImageButton {
        return ImageButton(ctx).apply {
            setImageDrawable(drawable)
            background = roundedBg(fill, 99)
            contentDescription = description
            scaleType = ImageView.ScaleType.CENTER
            setOnClickListener { onClick() }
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
        card.translationY = dp(32).toFloat()
        card.scaleX = 0.96f
        card.scaleY = 0.96f
        card.animate()
            .alpha(1f)
            .translationY(0f)
            .scaleX(1f)
            .scaleY(1f)
            .setDuration(240)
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
        personaText?.text = "Velora"
        statusText?.text = "Unlock to start"
        orbView?.update(level = 0f, active = false, muted = true, reducedMotion = isReducedMotion())
        muteButton?.visibility = View.GONE
        expandButton?.visibility = View.GONE
        hideButton?.visibility = View.GONE
        captionScroll?.visibility = View.VISIBLE
        userCaptionText?.visibility = View.GONE
        modelCaptionText?.apply {
            visibility = View.VISIBLE
            text = "Unlock your phone to start a voice session."
        }
        errorText?.visibility = View.GONE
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
        val reducedMotion = isReducedMotion()

        muteButton?.visibility = View.VISIBLE
        expandButton?.visibility = View.VISIBLE
        hideButton?.visibility = View.VISIBLE

        personaText?.text = state.personaName
        statusText?.text = when {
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

        orbView?.update(
            level = state.audioLevel.toFloat(),
            active = state.active && state.callState != "error",
            muted = state.muted,
            reducedMotion = reducedMotion,
        )

        val hasUser = state.userCaption.isNotBlank()
        val hasModel = state.modelCaption.isNotBlank()
        val hasError = !state.error.isNullOrBlank()

        userCaptionText?.apply {
            visibility = if (hasUser) View.VISIBLE else View.GONE
            if (hasUser) text = state.userCaption
        }
        modelCaptionText?.apply {
            visibility = if (hasModel) View.VISIBLE else View.GONE
            if (hasModel) text = state.modelCaption
        }
        errorText?.apply {
            visibility = if (hasError) View.VISIBLE else View.GONE
            if (hasError) text = state.error
        }
        captionScroll?.visibility = if (hasUser || hasModel || hasError) View.VISIBLE else View.GONE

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

        muteButton?.apply {
            contentDescription = if (state.muted) "Unmute microphone" else "Mute microphone"
            background = roundedBg(if (state.muted) p.accentSurface else p.subtleFill, 99)
            setImageDrawable(
                MicIconDrawable(
                    if (state.muted) p.accent else p.text,
                    dp(17),
                    muted = state.muted,
                ),
            )
        }
    }

    private class VeloraMiniOrbView(context: Context) : View(context) {
        private val haloPaint = Paint(Paint.ANTI_ALIAS_FLAG)
        private val corePaint = Paint(Paint.ANTI_ALIAS_FLAG)
        private var currentScale = 0.88f
        private var isMuted = false
        private var isActive = true

        fun update(level: Float, active: Boolean, muted: Boolean, reducedMotion: Boolean) {
            isActive = active
            isMuted = muted
            val target = when {
                !active || muted -> 0.78f
                else -> (0.85f + level.coerceIn(0f, 1f) * 0.28f).coerceIn(0.85f, 1.13f)
            }
            if (reducedMotion) {
                currentScale = target
                invalidate()
            } else {
                currentScale += (target - currentScale) * 0.45f
                invalidate()
            }
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val cx = width / 2f
            val cy = height / 2f
            val maxR = (minOf(width, height) / 2f)
            val coreR = maxR * 0.56f * currentScale
            val haloR = maxR * (if (isMuted || !isActive) 0.75f else 0.98f * currentScale)

            val primary = if (isMuted || !isActive) Color.parseColor("#6B6B80") else Color.parseColor("#6C63FF")
            val secondary = if (isMuted || !isActive) Color.parseColor("#4B4B5E") else Color.parseColor("#9D4EDD")
            val accent = if (isMuted || !isActive) Color.parseColor("#6B6B80") else Color.parseColor("#E040FB")

            haloPaint.shader = RadialGradient(
                cx,
                cy,
                haloR.coerceAtLeast(1f),
                intArrayOf(
                    Color.argb(if (isMuted || !isActive) 35 else 95, Color.red(primary), Color.green(primary), Color.blue(primary)),
                    Color.TRANSPARENT,
                ),
                floatArrayOf(0.25f, 1f),
                Shader.TileMode.CLAMP,
            )
            canvas.drawCircle(cx, cy, haloR, haloPaint)

            corePaint.shader = LinearGradient(
                cx - coreR,
                cy - coreR,
                cx + coreR,
                cy + coreR,
                intArrayOf(primary, secondary, accent),
                floatArrayOf(0f, 0.55f, 1f),
                Shader.TileMode.CLAMP,
            )
            canvas.drawCircle(cx, cy, coreR, corePaint)
        }
    }

    private class MicIconDrawable(
        color: Int,
        private val sizePx: Int,
        private val muted: Boolean,
    ) : Drawable() {
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            style = Paint.Style.STROKE
            strokeWidth = sizePx * 0.12f
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }

        override fun getIntrinsicWidth(): Int = sizePx
        override fun getIntrinsicHeight(): Int = sizePx

        override fun draw(canvas: Canvas) {
            val w = bounds.width().toFloat()
            val h = bounds.height().toFloat()
            val capRect = RectF(w * 0.35f, h * 0.14f, w * 0.65f, h * 0.58f)
            canvas.drawRoundRect(capRect, w * 0.15f, w * 0.15f, paint)

            val arcRect = RectF(w * 0.22f, h * 0.26f, w * 0.78f, h * 0.72f)
            canvas.drawArc(arcRect, 15f, 150f, false, paint)
            canvas.drawLine(w * 0.5f, h * 0.72f, w * 0.5f, h * 0.86f, paint)
            canvas.drawLine(w * 0.36f, h * 0.86f, w * 0.64f, h * 0.86f, paint)

            if (muted) {
                canvas.drawLine(w * 0.2f, h * 0.2f, w * 0.8f, h * 0.8f, paint)
            }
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

    private class ChevronDownIconDrawable(color: Int, private val sizePx: Int) : Drawable() {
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
            val path = Path().apply {
                moveTo(w * 0.22f, h * 0.36f)
                lineTo(w * 0.5f, h * 0.66f)
                lineTo(w * 0.78f, h * 0.36f)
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
