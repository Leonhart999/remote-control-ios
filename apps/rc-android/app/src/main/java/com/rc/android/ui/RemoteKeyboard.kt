package com.rc.android.ui

import android.content.Context
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.SystemClock
import android.text.Editable
import android.text.InputType
import android.text.Selection
import android.text.TextWatcher
import android.util.TypedValue
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.inputmethod.BaseInputConnection
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection
import android.view.inputmethod.InputConnectionWrapper
import android.view.inputmethod.InputMethodManager
import android.view.inputmethod.TextAttribute
import android.widget.EditText
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsAnimationCompat
import androidx.core.view.WindowInsetsCompat
import com.rc.android.input.KbmKeyCatalog

/** A Compose gesture or a queued main-thread delivery cannot outlive the editor that requested it. */
internal class ImeTapHandoff {
    var generation = 0L
        private set
    private var pending: Long? = null

    fun invalidate() { generation++; pending = null }
    fun send(gesture: Long?, submit: () -> Long?): Boolean {
        if (gesture != generation) return false
        pending = submit()
        return pending != null
    }
    fun take(seq: Long): Boolean {
        if (pending != seq) return false
        pending = null
        return true
    }
}

/** Windows set-1 scan codes used by the key bar and the keyboard sink. */
internal object Scan {
    const val ESC = 0x01
    const val BACKSPACE = 0x0E
    const val TAB = 0x0F
    const val ENTER = 0x1C
    const val CTRL = 0x1D
    const val SHIFT = 0x2A
    const val ALT = 0x38
    const val SPACE = 0x39
    const val CAPS = 0x3A
    const val WIN = 0xE05B
    const val HOME = 0xE047
    const val UP = 0xE048
    const val PGUP = 0xE049
    const val LEFT = 0xE04B
    const val RIGHT = 0xE04D
    const val END = 0xE04F
    const val DOWN = 0xE050
    const val PGDN = 0xE051
    const val DELETE = 0xE053

    fun f(n: Int): Int = when (n) {
        in 1..10 -> 0x3A + n
        11 -> 0x57
        else -> 0x58
    }
}

private val printableScans = KbmKeyCatalog.allKeys.mapNotNull { key ->
    key.shortLabel.singleOrNull()?.takeIf { it in '!'..'~' }?.let { it.lowercaseChar() to key.scan }
}.toMap()

/** US-layout key for a typed shortcut; other text stays text. */
internal fun charToScan(ch: Char): Int = when (ch) {
    ' ' -> Scan.SPACE
    '\n' -> Scan.ENTER
    '\t' -> Scan.TAB
    else -> printableScans[ch.lowercaseChar()] ?: 0
}

internal const val MODIFIER_LOCK_WINDOW_MS = MobileUiTokens.Gesture.modifierLockWindowMs
internal const val KEY_REPEAT_INITIAL_DELAY_MS = 320L

internal fun keyRepeatIntervalMs(step: Int): Long = (110L - step * 11L).coerceAtLeast(55L)


/** Half-open UTF-16 deletion span `[start, end)` inside the local composing buffer. */
internal data class DraftDeleteSpan(val start: Int, val end: Int)

/**
 * Whether `Activity.dispatchKeyEvent` should intercept a hardware keyboard event and send it
 * straight to the remote PC. Soft-keyboard / IME synthesized key events (`FLAG_SOFT_KEYBOARD`,
 * `deviceId <= 0`, or non-keyboard sources) and any event while a local `EditText` (such as
 * `RemoteDirectImeView`) has focus must never be hijacked.
 */
internal fun shouldForwardHardwareKeyToRemote(
    isFullscreen: Boolean,
    editTextFocused: Boolean,
    deviceId: Int,
    hasDevice: Boolean,
    isVirtualDevice: Boolean,
    isKeyboardSource: Boolean,
    flags: Int,
    keyCode: Int,
    isAlphabeticOrExternal: Boolean = true,
): Boolean {
    if (!isFullscreen || editTextFocused) return false
    if (deviceId <= 0 || !hasDevice || isVirtualDevice || !isKeyboardSource || !isAlphabeticOrExternal) return false
    if ((flags and KeyEvent.FLAG_SOFT_KEYBOARD) != 0) return false
    return keyCode != KeyEvent.KEYCODE_VOLUME_UP &&
        keyCode != KeyEvent.KEYCODE_VOLUME_DOWN
}

/**
 * Computes the UTF-16 `[start, end)` range to remove inside a non-empty composing buffer on
 * Backspace (`forward = false`) or Forward-Delete (`forward = true`), or `null` if nothing
 * can be deleted.
 *
 * - Deletes the active selection if `rawSelStart != rawSelEnd`.
 * - Falls back to deleting from the end/start if selection indices are invalid (`< 0`).
 * - Steps by full Unicode code points so surrogate pairs (emoji) are deleted cleanly.
 */
internal fun computeDraftDeleteRange(
    text: CharSequence,
    rawSelStart: Int,
    rawSelEnd: Int,
    forward: Boolean,
): DraftDeleteSpan? {
    val len = text.length
    if (len == 0) return null
    val hasValidSel = rawSelStart in 0..len && rawSelEnd in 0..len
    if (hasValidSel) {
        val start = minOf(rawSelStart, rawSelEnd)
        val end = maxOf(rawSelStart, rawSelEnd)
        if (end > start) return DraftDeleteSpan(start, end)
        return if (forward) {
            if (start >= len) null else DraftDeleteSpan(start, Character.offsetByCodePoints(text, start, 1))
        } else {
            if (start <= 0) null else DraftDeleteSpan(Character.offsetByCodePoints(text, start, -1), start)
        }
    }
    return if (forward) {
        DraftDeleteSpan(0, Character.offsetByCodePoints(text, 0, 1))
    } else {
        DraftDeleteSpan(Character.offsetByCodePoints(text, len, -1), len)
    }
}

/**
 * If an IME calls `deleteSurroundingText(before, after)` while text is selected (e.g. OEM IMEs
 * pressing Backspace with `"12#"` highlighted), Android's `BaseInputConnection` only deletes
 * characters outside the selection (doing nothing when `selectionStart == 0`). Returns the
 * selected `[start, end)` span to delete instead, or `null` to let the standard implementation run.
 */
internal fun selectedRangeForDeleteSurrounding(
    textLength: Int,
    rawSelStart: Int,
    rawSelEnd: Int,
    beforeLength: Int,
    afterLength: Int,
): DraftDeleteSpan? {
    if (textLength <= 0 || (beforeLength <= 0 && afterLength <= 0)) return null
    if (rawSelStart !in 0..textLength || rawSelEnd !in 0..textLength) return null
    val start = minOf(rawSelStart, rawSelEnd)
    val end = maxOf(rawSelStart, rawSelEnd)
    return if (end > start) DraftDeleteSpan(start, end) else null
}

/** Only the latest InputConnection may reach the editor. Posted work also belongs to a route. */
internal class DirectImeConnections {
    var generation = 0L
        private set
    private var retire: (() -> Unit)? = null
    val connected get() = retire != null

    fun replace(next: (() -> Unit)?) {
        val old = retire
        retire = next
        old?.invoke()
    }

    fun discard() {
        generation++
        replace(null)
    }

    fun runIfCurrent(captured: Long, action: () -> Unit) {
        if (captured == generation) action()
    }
}

internal fun shouldSkipRedundantDirectImeShow(
    imeVisible: Boolean,
    hasLiveConnection: Boolean,
): Boolean = imeVisible && hasLiveConnection

internal fun shouldForwardDraftEmptyBackspace(
    textLength: Int,
    composingStart: Int,
    composingEnd: Int,
): Boolean = textLength == 0 && composingStart < 0 && composingEnd < 0

/**
 * Zero-draft invisible IME sink (P2.3).
 *
 * Hosts Android's native IME `InputConnection` without showing any intermediate draft box:
 * - While the user is composing (e.g. Chinese pinyin candidates), the IME keeps its composing
 *   span inside the hidden buffer so the native candidate strip works smoothly.
 * - The instant text is committed (`commitText` or `finishComposingText`), it is forwarded
 *   directly to the remote PC and the hidden buffer is cleared.
 * - Backspace, Delete, Enter, Escape, and Tab go straight to the remote PC whenever no active
 *   IME composition is in progress.
 * - Rust routes finalized text through the active layout when a shortcut is armed.
 */
internal class RemoteDirectImeView(context: Context) : EditText(context) {
    interface Listener {
        /** Returns true when Rust consumed the finalized text as a shortcut. */
        fun onCommitText(text: String): Boolean

        /** Sends a single hardware key scan code to the remote PC. */
        fun onKey(scan: Int)

        /** Called on frame 0 when the system IME hide animation starts. */
        fun onImeHideAnimationStart() {}

        /** Called on frame 0 when Back is pressed while the soft IME is active. */
        fun onBackPressedPreIme() {}
    }

    private var rawListener: Listener? = null
    var listener: Listener?
        get() = if (acceptsInput()) rawListener else null
        set(value) {
            rawListener = value
        }
    var acceptsInput: () -> Boolean = { true }
    private val imm = context.getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager
    private var lastImeEnterMs = 0L
    private val icGeneration = DirectImeConnections()
    // A retired wrapper, including platform overloads we don't override, has no live editable
    // or key destination. Never retarget it to the next field's connection.
    private val retiredInput = object : BaseInputConnection(View(context), true) {
        override fun getEditable(): Editable? = null
        override fun sendKeyEvent(event: KeyEvent): Boolean = false
    }

    init {
        background = null
        setTextColor(Color.TRANSPARENT)
        setHintTextColor(Color.TRANSPARENT)
        highlightColor = Color.TRANSPARENT
        isCursorVisible = false
        setSingleLine(true)
        maxLines = 1
        setPadding(0, 0, 0, 0)
        alpha = 0f
        isFocusable = true
        isFocusableInTouchMode = true
        inputType = InputType.TYPE_CLASS_TEXT
        imeOptions = EditorInfo.IME_ACTION_NONE or
            EditorInfo.IME_FLAG_NO_EXTRACT_UI or
            EditorInfo.IME_FLAG_NO_FULLSCREEN

        setOnFocusChangeListener { _, hasFocus ->
            if (!hasFocus) discardComposing(restartIme = false)
        }

        setOnEditorActionListener { _, actionId, event ->
            val isAction = actionId == EditorInfo.IME_ACTION_SEND ||
                actionId == EditorInfo.IME_ACTION_DONE ||
                actionId == EditorInfo.IME_ACTION_GO ||
                actionId == EditorInfo.IME_ACTION_NEXT ||
                actionId == EditorInfo.IME_ACTION_SEARCH ||
                (actionId == EditorInfo.IME_NULL && (event == null || event.action == KeyEvent.ACTION_DOWN))
            if (isAction) {
                sendImeEnter()
                true
            } else {
                false
            }
        }

        ViewCompat.setWindowInsetsAnimationCallback(
            this,
            object : WindowInsetsAnimationCompat.Callback(DISPATCH_MODE_CONTINUE_ON_SUBTREE) {
                override fun onStart(
                    animation: WindowInsetsAnimationCompat,
                    bounds: WindowInsetsAnimationCompat.BoundsCompat,
                ): WindowInsetsAnimationCompat.BoundsCompat {
                    if ((animation.typeMask and WindowInsetsCompat.Type.ime()) != 0 &&
                        ViewCompat.getRootWindowInsets(this@RemoteDirectImeView)
                            ?.isVisible(WindowInsetsCompat.Type.ime()) == false
                    ) {
                        rawListener?.onImeHideAnimationStart()
                    }
                    return bounds
                }

                override fun onProgress(
                    insets: WindowInsetsCompat,
                    runningAnimations: MutableList<WindowInsetsAnimationCompat>,
                ): WindowInsetsCompat = insets
            },
        )
    }

    private fun deleteComposingLocally(forward: Boolean): Boolean {
        val e = editableText ?: return false
        val span = computeDraftDeleteRange(
            text = e,
            rawSelStart = Selection.getSelectionStart(e),
            rawSelEnd = Selection.getSelectionEnd(e),
            forward = forward,
        ) ?: return false
        e.delete(span.start, span.end)
        return true
    }

    private fun sendImeEnter() {
        // An editor action is not a commit. Let the IME finish its composing span first.
        if (!acceptsInput() || !editableText.isNullOrEmpty()) return
        val now = SystemClock.uptimeMillis()
        if (now - lastImeEnterMs < 70L) return
        lastImeEnterMs = now
        listener?.onKey(Scan.ENTER)
    }

    private fun clearComposition() {
        val buffer = editableText
        BaseInputConnection.removeComposingSpans(buffer)
        buffer.clear()
        Selection.setSelection(buffer, 0)
    }

    val hasLiveConnection: Boolean
        get() = icGeneration.connected

    fun discardComposing(restartIme: Boolean = true) {
        icGeneration.discard()
        clearComposition()
        lastImeEnterMs = 0L
        if (restartIme && isAttachedToWindow && hasWindowFocus() && hasFocus() && acceptsInput()) {
            imm.restartInput(this)
        }
    }

    fun showKeyboard() {
        if (!isAttachedToWindow || !hasWindowFocus() || !acceptsInput()) return
        isFocusable = true
        isFocusableInTouchMode = true
        if (!requestFocus()) return
        if (!icGeneration.connected) imm.restartInput(this)
        val controller = ViewCompat.getWindowInsetsController(this)
        if (controller != null) {
            controller.show(WindowInsetsCompat.Type.ime())
        } else {
            val generation = icGeneration.generation
            post {
                icGeneration.runIfCurrent(generation) {
                    if (isAttachedToWindow && hasWindowFocus() && hasFocus() && acceptsInput()) {
                        imm.showSoftInput(this, 0)
                    }
                }
            }
        }
    }

    fun releaseFocus() {
        isFocusableInTouchMode = false
        isFocusable = false
        if (hasFocus()) clearFocus()
    }

    fun hideKeyboard() {
        val wasFocused = hasFocus()
        isFocusableInTouchMode = false
        isFocusable = false
        if (!wasFocused) return
        ViewCompat.getWindowInsetsController(this)?.hide(WindowInsetsCompat.Type.ime())
            ?: imm.hideSoftInputFromWindow(windowToken, 0)
        clearFocus()
    }

    override fun onKeyPreIme(keyCode: Int, event: KeyEvent?): Boolean {
        if (keyCode == KeyEvent.KEYCODE_BACK && acceptsInput() && event != null && !event.isCanceled) {
            when (event.action) {
                KeyEvent.ACTION_DOWN -> return true
                KeyEvent.ACTION_UP -> {
                    listener?.onBackPressedPreIme()
                    return true
                }
            }
        }
        return super.onKeyPreIme(keyCode, event)
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        if (!acceptsInput()) return false
        when (keyCode) {
            KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_NUMPAD_ENTER -> {
                sendImeEnter()
                return true
            }
            KeyEvent.KEYCODE_DEL -> {
                if (editableText.isNullOrEmpty()) {
                    listener?.onKey(Scan.BACKSPACE)
                } else {
                    deleteComposingLocally(forward = false)
                }
                return true
            }
            KeyEvent.KEYCODE_FORWARD_DEL -> {
                if (editableText.isNullOrEmpty()) {
                    listener?.onKey(Scan.DELETE)
                } else {
                    deleteComposingLocally(forward = true)
                }
                return true
            }
            KeyEvent.KEYCODE_ESCAPE -> {
                listener?.onKey(Scan.ESC)
                return true
            }
            KeyEvent.KEYCODE_TAB -> {
                listener?.onKey(Scan.TAB)
                return true
            }
        }
        return super.onKeyDown(keyCode, event)
    }

    override fun onCreateInputConnection(outAttrs: EditorInfo): InputConnection? {
        icGeneration.replace(null)
        if (!acceptsInput()) return null
        val base = super.onCreateInputConnection(outAttrs) ?: return null
        var active = true

        outAttrs.imeOptions = (outAttrs.imeOptions and EditorInfo.IME_MASK_ACTION.inv()) or
            EditorInfo.IME_ACTION_NONE or
            EditorInfo.IME_FLAG_NO_EXTRACT_UI or
            EditorInfo.IME_FLAG_NO_FULLSCREEN
        val sink = object : InputConnectionWrapper(base, false) {
            private var consumedLocalDeleteDown = false

            private fun handleDeleteSurrounding(
                beforeLength: Int,
                afterLength: Int,
                fallback: () -> Boolean,
            ): Boolean {
                if (editableText.isNullOrEmpty()) {
                    repeat(beforeLength.coerceIn(0, 64)) { listener?.onKey(Scan.BACKSPACE) }
                    repeat(afterLength.coerceIn(0, 64)) { listener?.onKey(Scan.DELETE) }
                    return true
                }
                val e = editableText
                if (e != null) {
                    val selStart = Selection.getSelectionStart(e)
                    val selEnd = Selection.getSelectionEnd(e)
                    val selSpan = selectedRangeForDeleteSurrounding(
                        textLength = e.length,
                        rawSelStart = selStart,
                        rawSelEnd = selEnd,
                        beforeLength = beforeLength,
                        afterLength = afterLength,
                    )
                    if (selSpan != null) {
                        beginBatchEdit()
                        try {
                            e.delete(selSpan.start, selSpan.end)
                        } finally {
                            endBatchEdit()
                        }
                        return true
                    }
                    if (selStart !in 0..e.length || selEnd !in 0..e.length) {
                        Selection.setSelection(e, e.length)
                    }
                }
                return fallback()
            }

            private fun deleteInBufferBatched(forward: Boolean) {
                beginBatchEdit()
                try {
                    deleteComposingLocally(forward)
                } finally {
                    endBatchEdit()
                }
            }

            override fun deleteSurroundingText(beforeLength: Int, afterLength: Int): Boolean =
                handleDeleteSurrounding(beforeLength, afterLength) {
                    super.deleteSurroundingText(beforeLength, afterLength)
                }

            override fun deleteSurroundingTextInCodePoints(beforeLength: Int, afterLength: Int): Boolean =
                handleDeleteSurrounding(beforeLength, afterLength) {
                    super.deleteSurroundingTextInCodePoints(beforeLength, afterLength)
                }

            override fun commitText(txt: CharSequence, newCursorPosition: Int, attr: TextAttribute?): Boolean =
                commitText(txt, newCursorPosition)

            override fun setComposingText(txt: CharSequence, newCursorPosition: Int, attr: TextAttribute?): Boolean =
                setComposingText(txt, newCursorPosition)

            override fun commitText(txt: CharSequence?, newCursorPosition: Int): Boolean {
                val l = listener ?: return super.commitText(txt, newCursorPosition)
                val committed = txt?.toString().orEmpty()
                // Clear any active composing span so text never accumulates in the hidden buffer.
                beginBatchEdit()
                try {
                    clearComposition()
                } finally {
                    endBatchEdit()
                }
                imm.updateSelection(this@RemoteDirectImeView, 0, 0, -1, -1)
                if (committed.isNotEmpty() && l.onCommitText(committed)) {
                    post { if (active) imm.restartInput(this@RemoteDirectImeView) }
                }
                return true
            }

            override fun finishComposingText(): Boolean {
                val res = super.finishComposingText()
                val l = listener
                val pending = editableText?.toString().orEmpty()
                if (l != null && pending.isNotEmpty()) {
                    beginBatchEdit()
                    try {
                        clearComposition()
                    } finally {
                        endBatchEdit()
                    }
                    imm.updateSelection(this@RemoteDirectImeView, 0, 0, -1, -1)
                    l.onCommitText(pending)
                }
                return res
            }


            override fun sendKeyEvent(event: KeyEvent): Boolean {
                when (event.keyCode) {
                    KeyEvent.KEYCODE_DEL -> {
                        if (event.action == KeyEvent.ACTION_DOWN) {
                            if (!editableText.isNullOrEmpty()) {
                                consumedLocalDeleteDown = true
                                deleteInBufferBatched(forward = false)
                            } else if (!consumedLocalDeleteDown || event.repeatCount == 0) {
                                consumedLocalDeleteDown = false
                                listener?.onKey(Scan.BACKSPACE)
                            }
                        } else if (event.action == KeyEvent.ACTION_UP) {
                            consumedLocalDeleteDown = false
                        }
                        return true
                    }
                    KeyEvent.KEYCODE_FORWARD_DEL -> {
                        if (event.action == KeyEvent.ACTION_DOWN) {
                            if (!editableText.isNullOrEmpty()) {
                                consumedLocalDeleteDown = true
                                deleteInBufferBatched(forward = true)
                            } else if (!consumedLocalDeleteDown || event.repeatCount == 0) {
                                consumedLocalDeleteDown = false
                                listener?.onKey(Scan.DELETE)
                            }
                        } else if (event.action == KeyEvent.ACTION_UP) {
                            consumedLocalDeleteDown = false
                        }
                        return true
                    }
                    KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_NUMPAD_ENTER -> {
                        if (event.action == KeyEvent.ACTION_DOWN) {
                            sendImeEnter()
                        }
                        return true
                    }
                    KeyEvent.KEYCODE_ESCAPE -> {
                        if (event.action == KeyEvent.ACTION_DOWN) {
                            listener?.onKey(Scan.ESC)
                        }
                        return true
                    }
                    KeyEvent.KEYCODE_TAB -> {
                        if (event.action == KeyEvent.ACTION_DOWN) {
                            listener?.onKey(Scan.TAB)
                        }
                        return true
                    }
                }
                return super.sendKeyEvent(event)
            }
        }
        return InputConnectionWrapper(sink, true).also { wrapper ->
            icGeneration.replace {
                active = false
                wrapper.setTarget(retiredInput)
                base.closeConnection()
            }
        }
    }
}

/**
 * Native multiline draft EditText sharing the same Android View focus hierarchy as
 * [RemoteDirectImeView]. Keeping both Draft and Direct editors on Android's native View/IMM stack
 * lets focus transfer atomically in `InputMethodManager.startInputInner()` without Compose's
 * deferred `TextInputServiceAndroid.stopInput()` closing the window IME.
 */
internal class MorphDraftEditText(context: Context) : EditText(context) {
    var onTextChangedCallback: (String) -> Unit = {}
    var onFocusChangedCallback: (Boolean) -> Unit = {}
    var onEmptyBackspaceCallback: () -> Unit = {}
    var onBackPressedPreImeCallback: () -> Unit = {}
    var onLineCountChangedCallback: (Int) -> Unit = {}

    private val imm = context.getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager
    private var suppressTextWatcher = false
    private var lastReportedLineCount = 1

    init {
        background = null
        setPadding(0, 0, 0, 0)
        setTextColor(Color.WHITE)
        includeFontPadding = false
        gravity = Gravity.CENTER_VERTICAL or Gravity.START
        isVerticalScrollBarEnabled = false
        inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE
        imeOptions = EditorInfo.IME_FLAG_NO_EXTRACT_UI or EditorInfo.IME_FLAG_NO_FULLSCREEN
        val cursorWidthPx = (1.5f * resources.displayMetrics.density).toInt().coerceAtLeast(2)
        textCursorDrawable = GradientDrawable().apply {
            setColor(0xFFF5F5F7.toInt())
            setSize(cursorWidthPx, 0)
        }

        setOnFocusChangeListener { _, hasFocus ->
            onFocusChangedCallback(hasFocus)
        }

        addTextChangedListener(
            object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) = Unit
                override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) = Unit
                override fun afterTextChanged(s: Editable?) {
                    if (!suppressTextWatcher) {
                        onTextChangedCallback(s?.toString().orEmpty())
                    }
                    post { reportLineCount() }
                }
            },
        )

        addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
            reportLineCount()
        }
    }

    private fun reportLineCount() {
        val count = lineCount.coerceAtLeast(1)
        if (count != lastReportedLineCount) {
            lastReportedLineCount = count
            onLineCountChangedCallback(count)
        }
    }

    val hasPreedit: Boolean get() = BaseInputConnection.getComposingSpanStart(editableText) >= 0

    private fun isBufferEmptyWithoutComposing(): Boolean {
        val e = editableText ?: return true
        return shouldForwardDraftEmptyBackspace(
            textLength = e.length,
            composingStart = BaseInputConnection.getComposingSpanStart(e),
            composingEnd = BaseInputConnection.getComposingSpanEnd(e),
        )
    }

    fun applyTypography(textSizeSp: Float, lineHeightSp: Float, maxLinesCount: Int) {
        val targetTextPx = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, textSizeSp, resources.displayMetrics)
        if (kotlin.math.abs(textSize - targetTextPx) > 0.5f) {
            setTextSize(TypedValue.COMPLEX_UNIT_SP, textSizeSp)
        }
        val targetLinePx = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, lineHeightSp, resources.displayMetrics).toInt()
        if (lineHeight != targetLinePx && targetLinePx > 0) {
            lineHeight = targetLinePx
        }
        if (maxLines != maxLinesCount) {
            maxLines = maxLinesCount
            post { reportLineCount() }
        }
    }

    fun syncText(text: String) {
        if (editableText?.toString() == text) return
        suppressTextWatcher = true
        try {
            setText(text)
            setSelection(text.length)
        } finally {
            suppressTextWatcher = false
        }
        post { reportLineCount() }
    }

    fun showKeyboard() {
        if (!isAttachedToWindow || !hasWindowFocus()) return
        isFocusable = true
        isFocusableInTouchMode = true
        if (!requestFocus()) return
        ViewCompat.getWindowInsetsController(this)?.show(WindowInsetsCompat.Type.ime())
            ?: imm.showSoftInput(this, 0)
    }

    fun hideKeyboard() {
        if (!hasFocus()) return
        ViewCompat.getWindowInsetsController(this)?.hide(WindowInsetsCompat.Type.ime())
            ?: imm.hideSoftInputFromWindow(windowToken, 0)
        clearFocus()
    }

    override fun onKeyPreIme(keyCode: Int, event: KeyEvent?): Boolean {
        if (keyCode == KeyEvent.KEYCODE_BACK && event != null && !event.isCanceled) {
            when (event.action) {
                KeyEvent.ACTION_DOWN -> return true
                KeyEvent.ACTION_UP -> {
                    onBackPressedPreImeCallback()
                    return true
                }
            }
        }
        return super.onKeyPreIme(keyCode, event)
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        if (keyCode == KeyEvent.KEYCODE_DEL && isBufferEmptyWithoutComposing()) {
            onEmptyBackspaceCallback()
            return true
        }
        return super.onKeyDown(keyCode, event)
    }

    override fun onCreateInputConnection(outAttrs: EditorInfo): InputConnection? {
        val base = super.onCreateInputConnection(outAttrs) ?: return null
        outAttrs.imeOptions = outAttrs.imeOptions or
            EditorInfo.IME_FLAG_NO_EXTRACT_UI or
            EditorInfo.IME_FLAG_NO_FULLSCREEN
        return object : InputConnectionWrapper(base, false) {
            private var consumedEmptyDeleteDown = false

            override fun deleteSurroundingText(beforeLength: Int, afterLength: Int): Boolean {
                if (beforeLength > 0 && isBufferEmptyWithoutComposing()) {
                    repeat(beforeLength.coerceIn(0, 64)) { onEmptyBackspaceCallback() }
                    return true
                }
                return super.deleteSurroundingText(beforeLength, afterLength)
            }

            override fun deleteSurroundingTextInCodePoints(beforeLength: Int, afterLength: Int): Boolean {
                if (beforeLength > 0 && isBufferEmptyWithoutComposing()) {
                    repeat(beforeLength.coerceIn(0, 64)) { onEmptyBackspaceCallback() }
                    return true
                }
                return super.deleteSurroundingTextInCodePoints(beforeLength, afterLength)
            }

            override fun sendKeyEvent(event: KeyEvent): Boolean {
                if (event.keyCode == KeyEvent.KEYCODE_DEL) {
                    when (event.action) {
                        KeyEvent.ACTION_DOWN -> {
                            if (isBufferEmptyWithoutComposing()) {
                                consumedEmptyDeleteDown = true
                                onEmptyBackspaceCallback()
                                return true
                            }
                            consumedEmptyDeleteDown = false
                        }
                        KeyEvent.ACTION_UP -> {
                            if (consumedEmptyDeleteDown) {
                                consumedEmptyDeleteDown = false
                                return true
                            }
                        }
                    }
                }
                return super.sendKeyEvent(event)
            }
        }
    }
}
