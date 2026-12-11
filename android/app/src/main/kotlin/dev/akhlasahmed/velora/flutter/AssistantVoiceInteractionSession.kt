package dev.akhlasahmed.velora.flutter

import android.animation.ValueAnimator
import android.content.Context
import android.content.res.Configuration
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorFilter
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.SweepGradient
import android.graphics.Typeface
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.Drawable
import android.graphics.drawable.GradientDrawable
import android.media.AudioManager
import android.os.Bundle
import android.provider.Settings
import android.service.voice.VoiceInteractionSession
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.VelocityTracker
import android.view.View
import android.view.ViewConfiguration
import android.view.ViewGroup
import android.view.WindowManager
import android.view.animation.AccelerateDecelerateInterpolator
import android.view.animation.DecelerateInterpolator
import android.view.animation.LinearInterpolator
import android.view.animation.OvershootInterpolator
import android.widget.Button
import android.widget.FrameLayout
import android.widget.ImageButton
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

class AssistantVoiceInteractionSession(private val ctx: Context) : VoiceInteractionSession(ctx) {
    private var invocationId: String? = null
    private var lockedPromptActive = false
    private var isMinimized = false
    private var isDraggingOrb = false
    private var isOpeningApp = false
    private var lastToolActionsKey: String = ""
    private var lastAutoExpandedConfirmationId: String? = null

    private var rootView: TouchAwareFrameLayout? = null
    private var cardView: LinearLayout? = null
    private var floatingOrbView: FloatingOrbView? = null
    private var dismissTargetView: DismissTargetView? = null
    private var statusDotView: StatusPulseView? = null
    private var statusText: TextView? = null
    private var captionScroll: ScrollView? = null
    private var toolsContainer: LinearLayout? = null
    private var userCaptionText: TextView? = null
    private var modelCaptionText: TextView? = null
    private var errorText: TextView? = null
    private var actionButton: Button? = null
    private var muteButton: ImageButton? = null
    private var endButton: ImageButton? = null

    private val activeRect = Rect()
    private val locationTmp = IntArray(2)

    private data class Palette(
        val dark: Boolean,
        val surface: Int,
        val orbFill: Int,
        val subtleFill: Int,
        val border: Int,
        val text: Int,
        val muted: Int,
        val accent: Int,
        val accentSurface: Int,
        val accentBorder: Int,
        val primary: Int,
        val success: Int,
        val warning: Int,
        val danger: Int,
        val dangerSurface: Int,
    )

    private fun palette(): Palette {
        val dark = (ctx.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
            Configuration.UI_MODE_NIGHT_YES
        return if (dark) {
            Palette(
                dark = true,
                surface = Color.parseColor("#F20D0D14"),
                orbFill = Color.parseColor("#F5111526"),
                subtleFill = Color.parseColor("#16FFFFFF"),
                border = Color.parseColor("#252D41"),
                text = Color.WHITE,
                muted = Color.parseColor("#9CAAC0"),
                accent = Color.parseColor("#A5B4FC"),
                accentSurface = Color.parseColor("#28202448"),
                accentBorder = Color.parseColor("#73A5B4FC"),
                primary = Color.parseColor("#6C63FF"),
                success = Color.parseColor("#4CAF50"),
                warning = Color.parseColor("#FFB74D"),
                danger = Color.parseColor("#FCA5A5"),
                dangerSurface = Color.parseColor("#26FF5252"),
            )
        } else {
            Palette(
                dark = false,
                surface = Color.parseColor("#F7FFFFFF"),
                orbFill = Color.parseColor("#F8FFFFFF"),
                subtleFill = Color.parseColor("#0D171B2C"),
                border = Color.parseColor("#DBE2EC"),
                text = Color.parseColor("#171B2C"),
                muted = Color.parseColor("#53627A"),
                accent = Color.parseColor("#4338CA"),
                accentSurface = Color.parseColor("#1A4338CA"),
                accentBorder = Color.parseColor("#664338CA"),
                primary = Color.parseColor("#4F46E5"),
                success = Color.parseColor("#2E7D32"),
                warning = Color.parseColor("#D97706"),
                danger = Color.parseColor("#B91C1C"),
                dangerSurface = Color.parseColor("#1AB91C1C"),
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
        win.addFlags(
            WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                WindowManager.LayoutParams.FLAG_WATCH_OUTSIDE_TOUCH or
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
        )
    }

    private fun refreshTouchableRegion() {
        rootView?.requestLayout()
        window?.window?.decorView?.requestLayout()
    }

    override fun onComputeInsets(outInsets: Insets) {
        super.onComputeInsets(outInsets)
        if (!isMinimized || isDraggingOrb) {
            // Expanded card (or active orb drag): capture taps outside card
            // reliably across all OEMs so tapping outside shrinks to bubble.
            outInsets.touchableInsets = Insets.TOUCHABLE_INSETS_FRAME
            return
        }

        val orb = floatingOrbView
        if (orb != null &&
            orb.visibility == View.VISIBLE &&
            orb.width > 0 &&
            orb.height > 0
        ) {
            orb.getLocationInWindow(locationTmp)
            val pad = dp(4)
            activeRect.set(
                (locationTmp[0] - pad).coerceAtLeast(0),
                (locationTmp[1] - pad).coerceAtLeast(0),
                locationTmp[0] + orb.width + pad,
                locationTmp[1] + orb.height + pad,
            )
            outInsets.touchableInsets = Insets.TOUCHABLE_INSETS_REGION
            outInsets.touchableRegion.set(activeRect)
        } else {
            outInsets.touchableInsets = Insets.TOUCHABLE_INSETS_CONTENT
        }
    }

    override fun onCreateContentView(): View {
        configureFloatingWindow()
        window?.volumeControlStream = AudioManager.STREAM_MUSIC
        val p = palette()

        val root = TouchAwareFrameLayout(
            context = ctx,
            isExpanded = { !isMinimized && !lockedPromptActive && !isOpeningApp },
            getCardView = { cardView },
            onOutsideTouch = {
                if (!isMinimized && !lockedPromptActive && !isOpeningApp) {
                    minimizeToOrb()
                }
            },
        ).apply {
            layoutParams = ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            )
            clipChildren = false
            clipToPadding = false
        }
        rootView = root

        // ---- Expanded Assistant Bar ----
        val card = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            background = roundedBg(p.surface, 26, p.border, 1)
            setPadding(dp(16), dp(10), dp(14), dp(14))
            elevation = dp(16).toFloat()
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM,
            ).apply {
                setMargins(dp(16), dp(8), dp(16), dp(20))
            }
        }

        // Top handle hit zone: swipe UP to open full Velora app, swipe DOWN to shrink to bubble
        val handleHitArea = FrameLayout(ctx).apply {
            contentDescription = "Swipe up to open Velora, swipe down to minimize"
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                dp(26),
            ).apply {
                bottomMargin = dp(4)
            }
        }
        val handleBar = View(ctx).apply {
            background = roundedBg(p.muted, 99).apply { alpha = 115 }
            layoutParams = FrameLayout.LayoutParams(
                dp(36),
                dp(4),
                Gravity.CENTER,
            )
        }
        handleHitArea.addView(handleBar)
        card.addView(handleHitArea)
        attachHandleGestures(handleHitArea, card)
        attachSwipeToMinimize(card)

        // Scrollable captions + minimalist tool calls area
        val scroll = ScrollView(ctx).apply {
            visibility = View.GONE
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply {
                bottomMargin = dp(10)
            }
            isVerticalScrollBarEnabled = false
        }
        val captionCol = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
        }

        val toolsCol = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            visibility = View.GONE
            setPadding(0, 0, 0, dp(4))
        }
        toolsContainer = toolsCol

        val userTv = TextView(ctx).apply {
            setTextColor(p.muted)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
            maxLines = 2
            ellipsize = TextUtils.TruncateAt.END
            visibility = View.GONE
            setPadding(0, 0, 0, dp(3))
        }
        userCaptionText = userTv

        val modelTv = TextView(ctx).apply {
            setTextColor(p.text)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
            setLineSpacing(0f, 1.15f)
            maxLines = 4
            ellipsize = TextUtils.TruncateAt.END
            visibility = View.GONE
        }
        modelCaptionText = modelTv

        val errTv = TextView(ctx).apply {
            setTextColor(p.danger)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
            visibility = View.GONE
            setPadding(0, dp(2), 0, 0)
        }
        errorText = errTv

        captionCol.addView(userTv)
        captionCol.addView(toolsCol)
        captionCol.addView(modelTv)
        captionCol.addView(errTv)
        scroll.addView(captionCol)
        captionScroll = scroll
        card.addView(scroll)

        // Optional actionable setup button (shown only on error / lock screen)
        val actionBtn = Button(ctx).apply {
            text = "Open Settings"
            isAllCaps = false
            setTextColor(if (p.dark) p.accent else Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13.5f)
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            background = roundedBg(
                if (p.dark) p.accentSurface else p.primary,
                14,
                if (p.dark) p.accentBorder else null,
                1,
            )
            setPadding(dp(16), dp(8), dp(16), dp(8))
            minHeight = dp(40)
            minimumHeight = dp(40)
            visibility = View.GONE
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply {
                bottomMargin = dp(10)
            }
        }
        actionButton = actionBtn
        card.addView(actionBtn)

        // Footer row: [Live pulse dot] [Status]  [Mute] [Close]
        val footer = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }

        val dot = StatusPulseView(ctx, p.accent, p.muted, isReducedMotion()).apply {
            layoutParams = LinearLayout.LayoutParams(dp(12), dp(12)).apply {
                marginEnd = dp(9)
            }
        }
        statusDotView = dot
        footer.addView(dot)

        val status = TextView(ctx).apply {
            text = "Connecting…"
            setTextColor(p.text)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            gravity = Gravity.CENTER_VERTICAL
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        statusText = status
        footer.addView(status)

        val muteBtn = createIconButton(
            drawable = MicIconDrawable(p.text, dp(16), muted = false),
            fill = p.subtleFill,
            description = "Mute microphone",
        ) {
            it.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
            AssistantCoordinator.toggleMute(invocationId)
        }
        muteButton = muteBtn
        footer.addView(
            muteBtn,
            LinearLayout.LayoutParams(dp(34), dp(34)).apply { marginEnd = dp(6) },
        )

        val endBtn = createIconButton(
            drawable = CloseIconDrawable(p.danger, dp(13)),
            fill = p.dangerSurface,
            description = "End assistant session",
        ) {
            it.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
            AssistantCoordinator.endAssistantSession(invocationId)
            hide()
            finish()
        }
        endButton = endBtn
        footer.addView(endBtn, LinearLayout.LayoutParams(dp(34), dp(34)))

        card.addView(footer)
        cardView = card
        root.addView(card)

        // ---- Magnetic Drag-to-Close Target ('X' shown while dragging bubble) ----
        val dismissTarget = DismissTargetView(ctx, p).apply {
            visibility = View.GONE
            elevation = dp(14).toFloat()
            contentDescription = "Drag here to close assistant"
            layoutParams = FrameLayout.LayoutParams(
                dp(56),
                dp(56),
                Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL,
            ).apply {
                bottomMargin = dp(34)
            }
        }
        dismissTargetView = dismissTarget
        root.addView(dismissTarget)

        // ---- Minimized Gemini-style Floating Circle Bubble ----
        val orb = FloatingOrbView(ctx, p, isReducedMotion()).apply {
            visibility = View.GONE
            elevation = dp(20).toFloat()
            contentDescription = "Expand Velora Assistant"
            layoutParams = FrameLayout.LayoutParams(
                dp(60),
                dp(60),
                Gravity.BOTTOM or Gravity.END,
            ).apply {
                setMargins(dp(16), dp(16), dp(16), dp(30))
            }
        }
        attachOrbTouchInteraction(orb)
        floatingOrbView = orb
        root.addView(orb)

        return root
    }

    /// Shared velocity-aware vertical gesture handler for both the handle bar and
    /// the assistant card:
    /// - Swipe/flick UP -> smoothly transition into the main Velora app
    /// - Swipe/flick DOWN -> shrink into the floating Gemini-style bubble
    private fun attachHandleGestures(handle: View, card: View) {
        attachSheetVerticalGestures(target = handle, card = card, consumeDown = true)
    }

    private fun attachSwipeToMinimize(card: View) {
        attachSheetVerticalGestures(target = card, card = card, consumeDown = false)
    }

    private fun attachSheetVerticalGestures(
        target: View,
        card: View,
        consumeDown: Boolean,
    ) {
        val touchSlop = ViewConfiguration.get(ctx).scaledTouchSlop
        var startY = 0f
        var dragging = false
        var velocityTracker: VelocityTracker? = null
        target.setOnTouchListener { _, ev ->
            if (isMinimized || lockedPromptActive || isOpeningApp) {
                velocityTracker?.recycle()
                velocityTracker = null
                return@setOnTouchListener false
            }
            when (ev.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    startY = ev.rawY
                    dragging = false
                    velocityTracker?.recycle()
                    velocityTracker = VelocityTracker.obtain().apply {
                        addMovement(ev)
                    }
                    consumeDown
                }
                MotionEvent.ACTION_MOVE -> {
                    velocityTracker?.addMovement(ev)
                    val dy = ev.rawY - startY
                    val threshold = if (consumeDown) touchSlop * 0.55f else touchSlop.toFloat()
                    if (!dragging && abs(dy) > threshold) {
                        dragging = true
                        card.animate().cancel()
                    }
                    if (dragging) {
                        if (dy < 0f) {
                            // Pulling UP to open main Velora app
                            val up = (-dy).coerceAtMost(dp(180).toFloat())
                            card.translationY = -up * 0.62f
                            val grow = 1f + (up / dp(180)) * 0.025f
                            card.scaleX = grow
                            card.scaleY = grow
                            card.alpha = (1f - (up / dp(280))).coerceIn(0.72f, 1f)
                        } else {
                            // Pulling DOWN to shrink to bubble
                            card.translationY = dy * 0.65f
                            val shrink = (1f - (dy / dp(220)) * 0.08f).coerceIn(0.88f, 1f)
                            card.scaleX = shrink
                            card.scaleY = shrink
                            card.alpha = (1f - (dy / dp(150))).coerceIn(0.45f, 1f)
                        }
                        true
                    } else {
                        consumeDown
                    }
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    velocityTracker?.addMovement(ev)
                    velocityTracker?.computeCurrentVelocity(1000)
                    val vy = velocityTracker?.yVelocity ?: 0f
                    velocityTracker?.recycle()
                    velocityTracker = null
                    val wasDragging = dragging
                    dragging = false
                    if (!wasDragging) return@setOnTouchListener consumeDown
                    val dy = ev.rawY - startY
                    val isUp = ev.actionMasked == MotionEvent.ACTION_UP
                    val shouldOpenApp = isUp && (dy < -dp(32) || (vy < -650f && dy < -dp(14)))
                    val shouldMinimize = isUp && (dy > dp(42) || (vy > 650f && dy > dp(16)))
                    when {
                        shouldOpenApp -> openMainAppSmoothly()
                        shouldMinimize -> minimizeToOrb()
                        else -> {
                            card.animate()
                                .withLayer()
                                .translationY(0f)
                                .scaleX(1f)
                                .scaleY(1f)
                                .alpha(1f)
                                .setDuration(200)
                                .setInterpolator(OvershootInterpolator(1.04f))
                                .start()
                        }
                    }
                    true
                }
                else -> false
            }
        }
    }

    private fun openMainAppSmoothly() {
        if (isOpeningApp) return
        isOpeningApp = true
        val card = cardView
        card?.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
        // Launch MainActivity immediately so Android brings Velora to the foreground
        // in parallel with the sheet's upward exit animation (zero flash or dead gap).
        AssistantCoordinator.openMainApp(ctx, "/home", smoothTransition = true)
        if (card == null || isReducedMotion()) {
            hide()
            finish()
            return
        }
        card.animate().cancel()
        card.animate()
            .withLayer()
            .translationY(-dp(72).toFloat())
            .scaleX(1.02f)
            .scaleY(1.02f)
            .alpha(0f)
            .setDuration(170)
            .setInterpolator(DecelerateInterpolator(2.0f))
            .withEndAction {
                hide()
                finish()
            }
            .start()
    }

    private fun showDismissTarget() {
        val target = dismissTargetView ?: return
        target.animate().cancel()
        target.setDismissActive(false)
        target.visibility = View.VISIBLE
        if (isReducedMotion()) {
            target.alpha = 1f
            target.translationY = 0f
            target.scaleX = 1f
            target.scaleY = 1f
            return
        }
        target.alpha = 0f
        target.translationY = dp(64).toFloat()
        target.scaleX = 0.7f
        target.scaleY = 0.7f
        target.animate()
            .alpha(1f)
            .translationY(0f)
            .scaleX(1f)
            .scaleY(1f)
            .setDuration(220)
            .setInterpolator(OvershootInterpolator(1.25f))
            .start()
    }

    private fun hideDismissTarget() {
        val target = dismissTargetView ?: return
        target.animate().cancel()
        target.setDismissActive(false)
        if (isReducedMotion()) {
            target.visibility = View.GONE
            return
        }
        target.animate()
            .alpha(0f)
            .translationY(dp(56).toFloat())
            .scaleX(0.7f)
            .scaleY(0.7f)
            .setDuration(170)
            .setInterpolator(AccelerateDecelerateInterpolator())
            .withEndAction { target.visibility = View.GONE }
            .start()
    }

    private fun closeFromBubbleDismiss() {
        val orb = floatingOrbView
        val target = dismissTargetView
        orb?.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
        if (isReducedMotion()) {
            AssistantCoordinator.endAssistantSession(invocationId)
            hide()
            finish()
            return
        }
        orb?.animate()?.cancel()
        target?.animate()?.cancel()
        orb?.animate()
            ?.scaleX(0f)
            ?.scaleY(0f)
            ?.alpha(0f)
            ?.setDuration(170)
            ?.setInterpolator(AccelerateDecelerateInterpolator())
            ?.start()
        target?.animate()
            ?.scaleX(0f)
            ?.scaleY(0f)
            ?.alpha(0f)
            ?.setDuration(170)
            ?.setInterpolator(AccelerateDecelerateInterpolator())
            ?.withEndAction {
                AssistantCoordinator.endAssistantSession(invocationId)
                hide()
                finish()
            }
            ?.start()
    }

    private fun attachOrbTouchInteraction(orb: FloatingOrbView) {
        val touchSlop = ViewConfiguration.get(ctx).scaledTouchSlop
        var downRawX = 0f
        var downRawY = 0f
        var startTx = 0f
        var startTy = 0f
        var moved = false
        var inDismissZone = false
        val dismissRadius = dp(74).toFloat()

        orb.setOnTouchListener { v, ev ->
            val parent = rootView ?: return@setOnTouchListener false
            when (ev.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    v.animate().cancel()
                    downRawX = ev.rawX
                    downRawY = ev.rawY
                    startTx = v.translationX
                    startTy = v.translationY
                    moved = false
                    inDismissZone = false
                    v.animate().scaleX(0.92f).scaleY(0.92f).setDuration(90).start()
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = ev.rawX - downRawX
                    val dy = ev.rawY - downRawY
                    if (!moved && (abs(dx) > touchSlop || abs(dy) > touchSlop)) {
                        moved = true
                        isDraggingOrb = true
                        refreshTouchableRegion()
                        showDismissTarget()
                        v.animate().scaleX(1.04f).scaleY(1.04f).setDuration(110).start()
                    }
                    if (moved) {
                        val maxLeftShift = -(parent.width - v.width - dp(32)).coerceAtLeast(0).toFloat()
                        val maxUpShift = -(parent.height - v.height - dp(96)).coerceAtLeast(0).toFloat()
                        val rawTx = (startTx + dx).coerceIn(maxLeftShift, 0f)
                        val rawTy = (startTy + dy).coerceIn(maxUpShift, dp(16).toFloat())

                        // Check magnetic proximity to bottom-center 'X' dismiss target
                        val target = dismissTargetView
                        if (target != null && target.visibility == View.VISIBLE && target.width > 0) {
                            val orbBaseCx = v.left + v.width / 2f
                            val orbBaseCy = v.top + v.height / 2f
                            val orbCx = orbBaseCx + rawTx
                            val orbCy = orbBaseCy + rawTy
                            val targetCx = target.left + target.width / 2f
                            val targetCy = target.top + target.height / 2f
                            val dist = hypot((orbCx - targetCx).toDouble(), (orbCy - targetCy).toDouble()).toFloat()
                            val nowInZone = dist < dismissRadius

                            if (nowInZone != inDismissZone) {
                                inDismissZone = nowInZone
                                target.setDismissActive(nowInZone)
                                if (nowInZone) {
                                    v.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                                    target.animate()
                                        .scaleX(1.18f)
                                        .scaleY(1.18f)
                                        .setDuration(140)
                                        .setInterpolator(OvershootInterpolator(1.3f))
                                        .start()
                                    v.animate().scaleX(0.86f).scaleY(0.86f).setDuration(130).start()
                                } else {
                                    target.animate()
                                        .scaleX(1f)
                                        .scaleY(1f)
                                        .setDuration(140)
                                        .setInterpolator(DecelerateInterpolator(2f))
                                        .start()
                                    v.animate().scaleX(1.04f).scaleY(1.04f).setDuration(130).start()
                                }
                            }

                            if (inDismissZone) {
                                // Gentle magnetic pull toward the center of the 'X' target
                                val snapTx = targetCx - orbBaseCx
                                val snapTy = targetCy - orbBaseCy
                                v.translationX = rawTx + (snapTx - rawTx) * 0.45f
                                v.translationY = rawTy + (snapTy - rawTy) * 0.45f
                            } else {
                                v.translationX = rawTx
                                v.translationY = rawTy
                            }
                        } else {
                            v.translationX = rawTx
                            v.translationY = rawTy
                        }
                    }
                    true
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    val wasDragging = moved
                    val shouldDismiss = wasDragging && inDismissZone && ev.actionMasked == MotionEvent.ACTION_UP
                    isDraggingOrb = false
                    inDismissZone = false

                    if (!wasDragging && ev.actionMasked == MotionEvent.ACTION_UP) {
                        v.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                        expandFromOrb()
                    } else if (shouldDismiss) {
                        closeFromBubbleDismiss()
                    } else {
                        hideDismissTarget()
                        // Snap smoothly to nearest horizontal edge (left or right) while keeping Y
                        val maxLeftShift = -(parent.width - v.width - dp(32)).coerceAtLeast(0).toFloat()
                        val targetX = if (v.translationX < maxLeftShift / 2f) maxLeftShift else 0f
                        val clampedY = v.translationY.coerceAtMost(0f)
                        v.animate()
                            .translationX(targetX)
                            .translationY(clampedY)
                            .scaleX(1f)
                            .scaleY(1f)
                            .setDuration(260)
                            .setInterpolator(OvershootInterpolator(1.08f))
                            .withEndAction { refreshTouchableRegion() }
                            .start()
                    }
                    true
                }
                else -> false
            }
        }
    }

    private fun minimizeToOrb() {
        if (isMinimized || lockedPromptActive || isOpeningApp) return
        isMinimized = true
        isDraggingOrb = false
        val card = cardView
        val orb = floatingOrbView

        if (isReducedMotion()) {
            card?.visibility = View.GONE
            card?.translationY = 0f
            card?.scaleX = 1f
            card?.scaleY = 1f
            card?.alpha = 1f
            orb?.apply {
                visibility = View.VISIBLE
                alpha = 1f
                scaleX = 1f
                scaleY = 1f
            }
            refreshTouchableRegion()
            return
        }

        card?.animate()?.cancel()
        orb?.animate()?.cancel()

        card?.animate()
            ?.alpha(0f)
            ?.translationY(dp(30).toFloat())
            ?.scaleX(0.86f)
            ?.scaleY(0.86f)
            ?.setDuration(190)
            ?.setInterpolator(AccelerateDecelerateInterpolator())
            ?.withEndAction {
                if (isMinimized) {
                    card.visibility = View.GONE
                    card.translationY = 0f
                    card.scaleX = 1f
                    card.scaleY = 1f
                    refreshTouchableRegion()
                }
            }
            ?.start()

        orb?.apply {
            visibility = View.VISIBLE
            alpha = 0f
            scaleX = 0.48f
            scaleY = 0.48f
            animate()
                .alpha(1f)
                .scaleX(1f)
                .scaleY(1f)
                .setStartDelay(55)
                .setDuration(280)
                .setInterpolator(OvershootInterpolator(1.25f))
                .withEndAction { refreshTouchableRegion() }
                .start()
        }
        refreshTouchableRegion()
    }

    private fun expandFromOrb() {
        if (!isMinimized) return
        isMinimized = false
        isDraggingOrb = false
        dismissTargetView?.visibility = View.GONE
        val card = cardView
        val orb = floatingOrbView

        if (isReducedMotion()) {
            orb?.visibility = View.GONE
            card?.apply {
                visibility = View.VISIBLE
                alpha = 1f
                translationY = 0f
                scaleX = 1f
                scaleY = 1f
            }
            refreshTouchableRegion()
            return
        }

        card?.animate()?.cancel()
        orb?.animate()?.cancel()

        orb?.animate()
            ?.alpha(0f)
            ?.scaleX(0.55f)
            ?.scaleY(0.55f)
            ?.setDuration(150)
            ?.setInterpolator(AccelerateDecelerateInterpolator())
            ?.withEndAction {
                if (!isMinimized) {
                    orb.visibility = View.GONE
                    refreshTouchableRegion()
                }
            }
            ?.start()

        card?.apply {
            visibility = View.VISIBLE
            alpha = 0f
            translationY = dp(28).toFloat()
            scaleX = 0.93f
            scaleY = 0.93f
            animate()
                .alpha(1f)
                .translationY(0f)
                .scaleX(1f)
                .scaleY(1f)
                .setStartDelay(35)
                .setDuration(250)
                .setInterpolator(OvershootInterpolator(0.9f))
                .withEndAction { refreshTouchableRegion() }
                .start()
        }
        refreshTouchableRegion()
    }

    private fun createIconButton(
        drawable: Drawable,
        fill: Int,
        description: String,
        onClick: (View) -> Unit,
    ): ImageButton {
        return ImageButton(ctx).apply {
            setImageDrawable(drawable)
            background = roundedBg(fill, 99)
            contentDescription = description
            scaleType = ImageView.ScaleType.CENTER
            setOnClickListener { onClick(it) }
        }
    }

    override fun onShow(args: Bundle?, showFlags: Int) {
        super.onShow(args, showFlags)
        isOpeningApp = false
        isDraggingOrb = false
        dismissTargetView?.visibility = View.GONE
        configureFloatingWindow()
        statusDotView?.ensureAnimating()
        floatingOrbView?.ensureAnimating()

        if (isMinimized) {
            expandFromOrb()
        } else {
            animateEntrance()
        }

        val active = AssistantCoordinator.currentState
        val runningId = active.invocationId?.takeIf { active.active }
        val id = runningId ?: AssistantCoordinator.newInvocationId()
        invocationId = id

        if (AssistantCoordinator.isDeviceLocked(ctx)) {
            lockedPromptActive = true
            renderLockedState()
            return
        }

        lockedPromptActive = false
        AssistantCoordinator.closeSessionPanel = {
            hide()
            finish()
        }
        AssistantCoordinator.minimizeSessionPanel = {
            if (!isMinimized && !lockedPromptActive) minimizeToOrb()
        }
        if (runningId == null) AssistantCoordinator.invokeAssistant(ctx, id)
        AssistantCoordinator.setSessionListener { state ->
            if (state.invocationId == id) renderState(state)
        }
    }

    private fun animateEntrance() {
        val card = cardView ?: return
        floatingOrbView?.visibility = View.GONE
        card.visibility = View.VISIBLE
        if (isReducedMotion()) {
            card.alpha = 1f
            card.translationY = 0f
            card.scaleX = 1f
            card.scaleY = 1f
            refreshTouchableRegion()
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
            .withEndAction { refreshTouchableRegion() }
            .start()
    }

    override fun onHide() {
        statusDotView?.stopAnimation()
        floatingOrbView?.stopAnimation()
        AssistantCoordinator.closeSessionPanel = null
        AssistantCoordinator.minimizeSessionPanel = null
        AssistantCoordinator.setSessionListener(null)
        super.onHide()
    }

    override fun onDestroy() {
        statusDotView?.stopAnimation()
        floatingOrbView?.stopAnimation()
        AssistantCoordinator.closeSessionPanel = null
        AssistantCoordinator.minimizeSessionPanel = null
        AssistantCoordinator.setSessionListener(null)
        super.onDestroy()
    }

    private fun renderLockedState() {
        isMinimized = false
        floatingOrbView?.visibility = View.GONE
        cardView?.visibility = View.VISIBLE
        statusText?.text = "Unlock to start"
        muteButton?.visibility = View.GONE
        toolsContainer?.visibility = View.GONE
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
        refreshTouchableRegion()
    }

    private fun renderState(state: AssistantPanelState) {
        if (lockedPromptActive) return
        val p = palette()

        muteButton?.visibility = View.VISIBLE

        statusText?.text = when {
            state.callState == "error" && !state.actionLabel.isNullOrBlank() -> "Action needed"
            state.callState == "error" -> "Disconnected"
            state.muted -> "Muted"
            state.callState == "connecting" -> "Connecting…"
            state.callState == "connected" -> "Connected"
            state.callState == "listening" -> "Listening"
            state.callState == "thinking" -> "Thinking…"
            state.callState == "speaking" -> "Speaking"
            state.callState == "disconnected" -> "Disconnected"
            else -> "Ready"
        }

        // Update live pulse dot + floating orb visuals
        statusDotView?.updateState(
            callState = state.callState,
            muted = state.muted,
            isPlaying = state.isPlaying,
            audioLevel = state.audioLevel.toFloat(),
        )
        floatingOrbView?.updateState(
            callState = state.callState,
            muted = state.muted,
            isPlaying = state.isPlaying,
            audioLevel = state.audioLevel.toFloat(),
        )

        // Auto-expand once if a new tool confirmation arrives while minimized
        val pendingConf = state.toolActions.firstOrNull {
            it.status == "awaitingConfirmation" && !it.confirmationId.isNullOrBlank()
        }
        if (pendingConf != null &&
            isMinimized &&
            pendingConf.confirmationId != lastAutoExpandedConfirmationId
        ) {
            lastAutoExpandedConfirmationId = pendingConf.confirmationId
            expandFromOrb()
        }

        // Rebuild minimalist tool rows only when toolActions actually changed
        val toolKey = state.toolActions.joinToString("|") {
            "${it.callId}:${it.status}:${it.summary}:${it.confirmationId}"
        }
        if (toolKey != lastToolActionsKey) {
            lastToolActionsKey = toolKey
            renderToolActions(state.toolActions, p)
        }

        val hasTools = state.toolActions.isNotEmpty()
        val hasUser = state.userCaption.isNotBlank()
        val hasModel = state.modelCaption.isNotBlank()
        // Never surface raw technical/network errors on the assistant bar;
        // only show user-actionable setup prompts that include an action button.
        val hasError = !state.error.isNullOrBlank() && !state.actionLabel.isNullOrBlank()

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
        captionScroll?.visibility =
            if (hasTools || hasUser || hasModel || hasError) View.VISIBLE else View.GONE

        if (!state.actionLabel.isNullOrBlank()) {
            actionButton?.visibility = View.VISIBLE
            actionButton?.text = state.actionLabel
            actionButton?.contentDescription = state.actionLabel
            actionButton?.setOnClickListener {
                val route = when (state.actionType) {
                    "apiKey" -> "/settings/api-key"
                    "exactAlarmPermission", "contactsPermission" -> "/settings/tools"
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
                    dp(16),
                    muted = state.muted,
                ),
            )
        }

        if (!isMinimized) {
            refreshTouchableRegion()
        }
    }

    private fun renderToolActions(actions: List<AssistantToolAction>, p: Palette) {
        val container = toolsContainer ?: return
        container.removeAllViews()
        if (actions.isEmpty()) {
            container.visibility = View.GONE
            return
        }
        container.visibility = View.VISIBLE

        val shown = actions.take(3)
        for ((idx, action) in shown.withIndex()) {
            if (action.status == "awaitingConfirmation" && !action.confirmationId.isNullOrBlank()) {
                container.addView(buildConfirmationRow(action, p))
            } else {
                container.addView(buildToolTraceRow(action, p))
            }
            if (idx < shown.lastIndex) {
                container.addView(
                    View(ctx).apply {
                        layoutParams = LinearLayout.LayoutParams(
                            ViewGroup.LayoutParams.MATCH_PARENT,
                            dp(4),
                        )
                    },
                )
            }
        }
    }

    /// Minimalist uncontainerized trace row matching HomeScreen's clean tool view.
    private fun buildToolTraceRow(action: AssistantToolAction, p: Palette): View {
        val row = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, dp(2), 0, dp(2))
        }

        val iconColor = when (action.status) {
            "succeeded" -> p.success
            "failed" -> p.danger
            "permissionRequired" -> p.warning
            "running" -> p.accent
            else -> p.muted
        }

        val iconView = ImageView(ctx).apply {
            setImageDrawable(ToolStatusIconDrawable(action.status, iconColor, dp(13)))
            layoutParams = LinearLayout.LayoutParams(dp(13), dp(13)).apply {
                marginEnd = dp(7)
            }
        }
        row.addView(iconView)

        val labelText = when {
            action.summary.isNotBlank() -> action.summary
            action.displayName.isNotBlank() -> action.displayName
            else -> action.toolName
        }

        val textView = TextView(ctx).apply {
            text = labelText
            setTextColor(if (action.status == "failed") p.danger else p.muted)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.2f)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        row.addView(textView)
        return row
    }

    /// Minimalist uncontainerized left-accent-rail confirmation row matching HomeScreen.
    private fun buildConfirmationRow(action: AssistantToolAction, p: Palette): View {
        val confId = action.confirmationId ?: return buildToolTraceRow(action, p)

        val wrapper = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(0, dp(4), 0, dp(4))
        }

        // Sleek 2dp vertical accent rail
        val rail = View(ctx).apply {
            background = roundedBg(p.accent, 99)
            layoutParams = LinearLayout.LayoutParams(
                dp(2),
                ViewGroup.LayoutParams.MATCH_PARENT,
            ).apply {
                marginEnd = dp(10)
            }
        }
        wrapper.addView(rail)

        val content = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }

        val titleTv = TextView(ctx).apply {
            text = action.displayName.ifBlank { "Confirm action" }
            setTextColor(p.text)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        }
        content.addView(titleTv)

        if (action.summary.isNotBlank()) {
            val subTv = TextView(ctx).apply {
                text = action.summary
                setTextColor(p.muted)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
                maxLines = 2
                ellipsize = TextUtils.TruncateAt.END
                setPadding(0, dp(1), 0, 0)
            }
            content.addView(subTv)
        }

        // Flush-left compact Confirm / Decline pills
        val actionsRow = LinearLayout(ctx).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.START or Gravity.CENTER_VERTICAL
            setPadding(0, dp(7), 0, 0)
        }

        val confirmPill = TextView(ctx).apply {
            text = "Confirm"
            setTextColor(p.accent)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            background = roundedBg(p.accentSurface, 99, p.accentBorder, 1)
            setPadding(dp(12), dp(5), dp(12), dp(5))
            setOnClickListener {
                it.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                AssistantCoordinator.confirmToolAction(invocationId, confId)
            }
        }
        actionsRow.addView(
            confirmPill,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply { marginEnd = dp(8) },
        )

        val declinePill = TextView(ctx).apply {
            text = "Decline"
            setTextColor(p.muted)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            background = roundedBg(p.subtleFill, 99, p.border, 1)
            setPadding(dp(12), dp(5), dp(12), dp(5))
            setOnClickListener {
                it.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                AssistantCoordinator.cancelToolAction(invocationId, confId)
            }
        }
        actionsRow.addView(declinePill)

        content.addView(actionsRow)
        wrapper.addView(content)
        return wrapper
    }

    // ---- Custom Views & Drawables ----

    private class TouchAwareFrameLayout(
        context: Context,
        private val isExpanded: () -> Boolean,
        private val getCardView: () -> View?,
        private val onOutsideTouch: () -> Unit,
    ) : FrameLayout(context) {
        private val cardRect = Rect()

        override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
            if (ev.actionMasked == MotionEvent.ACTION_OUTSIDE) {
                onOutsideTouch()
                return false
            }
            if (ev.actionMasked == MotionEvent.ACTION_DOWN && isExpanded()) {
                val card = getCardView()
                if (card != null && card.visibility == View.VISIBLE) {
                    card.getHitRect(cardRect)
                    if (!cardRect.contains(ev.x.toInt(), ev.y.toInt())) {
                        onOutsideTouch()
                        return true
                    }
                }
            }
            return super.dispatchTouchEvent(ev)
        }
    }

    /// Circular magnetic 'X' dismiss target shown at bottom-center while dragging the floating bubble.
    private class DismissTargetView(
        context: Context,
        private val p: Palette,
    ) : View(context) {
        private var hovered = false

        private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
        }
        private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 3f
        }
        private val crossPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
            strokeWidth = 5f
        }

        fun setDismissActive(isHovered: Boolean) {
            if (hovered != isHovered) {
                hovered = isHovered
                invalidate()
            }
        }

        override fun onDraw(canvas: Canvas) {
            val cx = width / 2f
            val cy = height / 2f
            val r = min(cx, cy) - 3f

            fillPaint.color = if (hovered) {
                Color.parseColor("#EF4444")
            } else if (p.dark) {
                Color.parseColor("#E6161926")
            } else {
                Color.parseColor("#F0FFFFFF")
            }
            canvas.drawCircle(cx, cy, r, fillPaint)

            strokePaint.color = if (hovered) {
                Color.parseColor("#FCA5A5")
            } else {
                p.border
            }
            canvas.drawCircle(cx, cy, r, strokePaint)

            crossPaint.color = if (hovered) Color.WHITE else p.text
            val arm = r * 0.32f
            canvas.drawLine(cx - arm, cy - arm, cx + arm, cy + arm, crossPaint)
            canvas.drawLine(cx + arm, cy - arm, cx - arm, cy + arm, crossPaint)
        }
    }

    /// Minimalist reactive status indicator dot in the expanded assistant footer.
    private class StatusPulseView(
        context: Context,
        private val accentColor: Int,
        private val mutedColor: Int,
        private val reducedMotion: Boolean,
    ) : View(context) {
        private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = accentColor
        }
        private val haloPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = accentColor
        }

        private var phase = 0f
        private var targetLevel = 0f
        private var smoothLevel = 0f
        private var isMuted = false
        private var isActive = true
        private var animator: ValueAnimator? = null

        init {
            if (!reducedMotion) startAnimation()
        }

        fun updateState(callState: String, muted: Boolean, isPlaying: Boolean, audioLevel: Float) {
            isMuted = muted
            isActive = callState != "disconnected" && callState != "error"
            targetLevel = when {
                muted || !isActive -> 0f
                isPlaying -> max(audioLevel, 0.35f)
                callState == "thinking" || callState == "connecting" -> 0.45f
                else -> audioLevel
            }.coerceIn(0f, 1f)
            if (reducedMotion) invalidate()
        }

        private fun startAnimation() {
            animator?.cancel()
            animator = ValueAnimator.ofFloat(0f, (Math.PI * 2).toFloat()).apply {
                duration = 1800L
                repeatCount = ValueAnimator.INFINITE
                interpolator = LinearInterpolator()
                addUpdateListener {
                    phase = it.animatedValue as Float
                    smoothLevel += (targetLevel - smoothLevel) * 0.25f
                    invalidate()
                }
                start()
            }
        }

        fun ensureAnimating() {
            if (!reducedMotion && animator == null) startAnimation()
        }

        fun stopAnimation() {
            animator?.cancel()
            animator = null
        }

        override fun onDetachedFromWindow() {
            stopAnimation()
            super.onDetachedFromWindow()
        }

        override fun onDraw(canvas: Canvas) {
            val cx = width / 2f
            val cy = height / 2f
            val maxR = min(cx, cy)
            val baseColor = if (isMuted || !isActive) mutedColor else accentColor

            if (!isMuted && isActive) {
                val breathe = ((sin(phase.toDouble()) + 1.0) / 2.0).toFloat()
                val haloR = maxR * (0.58f + 0.42f * max(breathe * 0.55f, smoothLevel))
                haloPaint.color = baseColor
                haloPaint.alpha = (45 + (smoothLevel * 75)).toInt().coerceIn(30, 125)
                canvas.drawCircle(cx, cy, haloR, haloPaint)
            }

            fillPaint.color = baseColor
            fillPaint.alpha = if (isMuted) 140 else 255
            canvas.drawCircle(cx, cy, maxR * 0.42f, fillPaint)
        }
    }

    /// Lively Gemini-style minimized floating circular bubble with rotating luminous
    /// indigo-violet ring and 4 real-time reactive voice bars.
    private class FloatingOrbView(
        context: Context,
        private val p: Palette,
        private val reducedMotion: Boolean,
    ) : View(context) {
        private val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = p.orbFill
        }
        private val auraPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            color = p.primary
        }
        private val ringPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 4.2f
        }
        private val mutedRingPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            color = p.border
            strokeWidth = 2.6f
        }
        private val barPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            color = p.accent
            strokeCap = Paint.Cap.ROUND
        }

        private val gradientMatrix = Matrix()
        private var ringShader: SweepGradient? = null
        private var lastSize = 0

        private var phase = 0f
        private var targetLevel = 0.22f
        private var smoothLevel = 0.22f
        private var isMuted = false
        private var isSpeaking = false
        private var isThinking = false
        private var animator: ValueAnimator? = null

        init {
            if (!reducedMotion) startAnimation()
        }

        fun updateState(callState: String, muted: Boolean, isPlaying: Boolean, audioLevel: Float) {
            isMuted = muted
            isSpeaking = isPlaying || callState == "speaking"
            isThinking = callState == "thinking" || callState == "connecting"
            targetLevel = when {
                muted -> 0.05f
                isSpeaking -> max(audioLevel, 0.48f)
                isThinking -> 0.50f
                else -> max(audioLevel, 0.20f)
            }.coerceIn(0f, 1f)
            if (reducedMotion) invalidate()
        }

        private fun startAnimation() {
            animator?.cancel()
            animator = ValueAnimator.ofFloat(0f, (Math.PI * 2).toFloat()).apply {
                duration = 2200L
                repeatCount = ValueAnimator.INFINITE
                interpolator = LinearInterpolator()
                addUpdateListener {
                    phase = it.animatedValue as Float
                    smoothLevel += (targetLevel - smoothLevel) * 0.22f
                    invalidate()
                }
                start()
            }
        }

        fun ensureAnimating() {
            if (!reducedMotion && animator == null) startAnimation()
        }

        fun stopAnimation() {
            animator?.cancel()
            animator = null
        }

        override fun onDetachedFromWindow() {
            stopAnimation()
            super.onDetachedFromWindow()
        }

        override fun onDraw(canvas: Canvas) {
            val cx = width / 2f
            val cy = height / 2f
            val radius = min(cx, cy) - 5f
            if (radius <= 0f) return

            if (width != lastSize) {
                lastSize = width
                ringShader = SweepGradient(
                    cx,
                    cy,
                    intArrayOf(
                        Color.parseColor("#6366F1"),
                        Color.parseColor("#A855F7"),
                        Color.parseColor("#38BDF8"),
                        Color.parseColor("#6366F1"),
                    ),
                    floatArrayOf(0f, 0.35f, 0.7f, 1f),
                )
                ringPaint.shader = ringShader
            }

            val pulse = ((sin(phase.toDouble()) + 1.0) / 2.0).toFloat()

            // Soft reactive ambient aura
            if (!isMuted) {
                auraPaint.color = if (isSpeaking) Color.parseColor("#A855F7") else p.primary
                auraPaint.strokeWidth = 3.5f + smoothLevel * 4.5f
                auraPaint.alpha = (38 + (max(pulse * 0.45f, smoothLevel) * 90)).toInt().coerceIn(28, 140)
                canvas.drawCircle(cx, cy, radius + 1.2f, auraPaint)
            }

            // Solid obsidian / light inner circle
            bgPaint.color = p.orbFill
            canvas.drawCircle(cx, cy, radius - 1.5f, bgPaint)

            // Rotating luminous gradient ring (or subtle border when muted)
            if (isMuted) {
                canvas.drawCircle(cx, cy, radius - 1.5f, mutedRingPaint)
            } else {
                val deg = (phase / (Math.PI * 2).toFloat()) * 360f
                gradientMatrix.setRotate(deg, cx, cy)
                ringShader?.setLocalMatrix(gradientMatrix)
                ringPaint.strokeWidth = 3.6f + smoothLevel * 1.4f
                canvas.drawCircle(cx, cy, radius - 1.5f, ringPaint)
            }

            // 4 lively reactive equalizer bars inside the orb
            barPaint.color = if (isMuted) p.muted else p.accent
            barPaint.strokeWidth = radius * 0.11f

            val spacing = radius * 0.21f
            val maxBarHalf = radius * 0.36f
            val minBarHalf = radius * 0.08f
            val amp = if (isMuted) 0.12f else (0.38f + smoothLevel * 0.62f)
            val weights = floatArrayOf(0.75f, 1.0f, 0.92f, 0.70f)
            val offsets = floatArrayOf(0.0f, 1.15f, 2.3f, 3.45f)

            for (i in 0 until 4) {
                val x = cx + (i - 1.5f) * spacing
                val wave = if (isMuted) {
                    0.2f
                } else {
                    ((sin((phase * 1.6f + offsets[i]).toDouble()) + 1.0) / 2.0).toFloat()
                }
                val h = minBarHalf + (maxBarHalf - minBarHalf) * max(wave, 0.22f) * weights[i] * amp
                canvas.drawLine(x, cy - h, x, cy + h, barPaint)
            }
        }
    }

    private class ToolStatusIconDrawable(
        private val status: String,
        color: Int,
        private val sizePx: Int,
    ) : Drawable() {
        private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            style = Paint.Style.STROKE
            strokeWidth = sizePx * 0.14f
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            style = Paint.Style.FILL
        }

        override fun getIntrinsicWidth(): Int = sizePx
        override fun getIntrinsicHeight(): Int = sizePx

        override fun draw(canvas: Canvas) {
            val w = bounds.width().toFloat()
            val h = bounds.height().toFloat()
            when (status) {
                "succeeded" -> {
                    canvas.drawLine(w * 0.18f, h * 0.52f, w * 0.42f, h * 0.76f, strokePaint)
                    canvas.drawLine(w * 0.42f, h * 0.76f, w * 0.84f, h * 0.26f, strokePaint)
                }
                "failed" -> {
                    canvas.drawLine(w * 0.24f, h * 0.24f, w * 0.76f, h * 0.76f, strokePaint)
                    canvas.drawLine(w * 0.76f, h * 0.24f, w * 0.24f, h * 0.76f, strokePaint)
                }
                "running" -> {
                    val r = RectF(w * 0.16f, h * 0.16f, w * 0.84f, h * 0.84f)
                    canvas.drawArc(r, -60f, 250f, false, strokePaint)
                }
                "permissionRequired" -> {
                    canvas.drawLine(w * 0.5f, h * 0.20f, w * 0.5f, h * 0.58f, strokePaint)
                    canvas.drawCircle(w * 0.5f, h * 0.78f, w * 0.08f, fillPaint)
                }
                else -> {
                    canvas.drawCircle(w * 0.5f, h * 0.5f, w * 0.24f, fillPaint)
                }
            }
        }

        override fun setAlpha(alpha: Int) {
            strokePaint.alpha = alpha
            fillPaint.alpha = alpha
        }

        override fun setColorFilter(colorFilter: ColorFilter?) {
            strokePaint.colorFilter = colorFilter
            fillPaint.colorFilter = colorFilter
        }

        @Deprecated("Deprecated in Java")
        override fun getOpacity(): Int = PixelFormat.TRANSLUCENT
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
