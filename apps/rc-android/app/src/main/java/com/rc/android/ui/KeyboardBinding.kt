package com.rc.android.ui

import androidx.compose.runtime.*
import com.rc.android.input.KbmJson
import com.rc.android.input.json

private val modifierNames = mapOf(
    Scan.CTRL to "ctrl", Scan.ALT to "alt", Scan.SHIFT to "shift", Scan.WIN to "meta",
    0xE01D to "right_ctrl", 0xE038 to "right_alt", 0x36 to "right_shift", 0xE05C to "right_meta",
)
private val modifierScans = modifierNames.entries.associate { (scan, name) -> name to scan }

internal enum class KeyboardCommit { Text, Chord }

internal class KeyPress(val owner: KeyboardBinding, val gesture: Long = 0)

/** One native input binding. Only ordinary keys have Android-owned wire lifetimes. */
internal class KeyboardBinding(
    val token: Long,
    private val authorized: () -> Boolean,
    private val dispatch: (String) -> String,
    private val key: (Long, Int, Boolean) -> Unit,
    private val text: (Long, String) -> Unit,
) {
    private var live = true
    val available get() = live && authorized()
    var states by mutableStateOf(emptyMap<Int, KeyBarModState>())
        private set
    var anyActive by mutableStateOf(false)
        private set
    private val held = linkedMapOf<Int, KeyPress>()
    private val wireToken = token.toULong().toString().toBigDecimal()

    private fun request(op: String, vararg fields: Pair<String, Any?>) =
        KbmJson(dispatch(json(mapOf("op" to op, "token" to wireToken, *fields)))).parse() as Map<*, *>

    private fun call(op: String, vararg fields: Pair<String, Any?>, discardEdges: Boolean = false): Map<*, *>? {
        if (!discardEdges && !available) return null
        val reply = request(op, *fields)
        if (reply["ok"] != true) return null
        val projected = reply["states"] as Map<*, *>
        states = modifierNames.mapValues { (_, name) -> when (projected[name]) {
            "off" -> KeyBarModState.Off
            "armed" -> KeyBarModState.Armed
            "locked" -> KeyBarModState.Locked
            else -> error("Unknown modifier state for $name")
        } }
        anyActive = reply["any_active"] as Boolean
        if (!discardEdges) (reply["edges"] as List<*>?)?.forEach {
            val edge = it as List<*>
            send(modifierScans.getValue(edge[0] as String), edge[1] as Boolean)
        }
        return reply
    }

    fun setup(mac: Boolean) = call("modifier_setup", "lock_window_ms" to MODIFIER_LOCK_WINDOW_MS,
        "meta_taps_start" to !mac) != null

    private fun action(kind: String, vararg fields: Pair<String, Any?>) =
        call("modifier_action", "action" to mapOf("kind" to kind, *fields))

    fun press(scan: Int) = action("press", "key" to modifierNames.getValue(scan))?.let {
        KeyPress(this, (it["gesture"] as Number).toLong())
    }

    /** Whether this exact release locked the cap (for the second haptic). */
    fun release(scan: Int, cancelled: Boolean, press: KeyPress): Boolean {
        if (press.owner !== this) return false
        val before = states[scan]
        action("release", "key" to modifierNames.getValue(scan), "gesture" to press.gesture,
            "cancelled" to cancelled) ?: return false
        return before != KeyBarModState.Locked && states[scan] == KeyBarModState.Locked
    }

    private fun send(scan: Int, down: Boolean) { if (available) key(token, scan, down) }
    private fun tap(scan: Int) { send(scan, true); send(scan, false) }
    fun begin(consume: Boolean) = action("begin_chord", "consume_one_shots" to consume) != null
    private fun end() { if (held.keys.none { it != Scan.CAPS }) action("end_chord") }
    fun releaseArmed() { action("release_armed") }

    fun keyDown(scan: Int): KeyPress? {
        if (scan == Scan.CAPS) { if (!available) return null } else if (!begin(true)) return null
        return KeyPress(this).also { held[scan] = it; send(scan, true) }
    }
    fun repeat(scan: Int, press: KeyPress) { if (held[scan] === press) send(scan, true) }
    fun keyUp(scan: Int, press: KeyPress) {
        if (held[scan] !== press) return
        held.remove(scan)
        send(scan, false)
        if (scan != Scan.CAPS) end()
    }
    fun collapse() {
        if (held.isEmpty()) return
        held.keys.forEach { send(it, false) }
        held.clear()
        end()
    }
    fun releaseAll() {
        held.keys.forEach { send(it, false) }
        held.clear()
        action("release_all")
    }
    // The activity's ReleaseAll owns wire cleanup on focus loss. Reset the reducer only.
    fun forgetReleased() {
        if (!anyActive && held.isEmpty()) return
        held.clear()
        call("modifier_action", "action" to mapOf("kind" to "release_all"), discardEdges = true)
    }
    fun retire() { live = false; held.clear() }

    fun shortcut(scan: Int, mods: List<Int> = emptyList()) {
        if (!begin(true)) return
        val extra = if (mods.isEmpty()) mods else {
            val down = action("snapshot")?.get("wire_down") as List<*>? ?: return
            mods.filterNot { modifierNames[it] in down }
        }
        extra.forEach { send(it, true) }
        tap(scan)
        extra.asReversed().forEach { send(it, false) }
        end()
    }

    private var editorGeneration: Long? = null
    fun editor(intent: String): Long? {
        if (intent != "hide" && !available) return null
        val reply = request("ime_transition", "intent" to intent)
        val generation = (reply["generation"] as Number?)?.toLong()
        editorGeneration = generation.takeUnless { intent == "hide" }
        return generation
    }

    private var committing = false
    private var chord: String? = null
    fun acceptChord(source: Long, generation: Long, value: String) {
        if (committing && source == token && editorGeneration == generation && available) chord = value
    }
    /** Rust chooses Text vs ChordText. Drain its synchronous callback after returning from JNI. */
    fun commit(generation: Long, submit: () -> Boolean): KeyboardCommit? {
        if (!available || generation != editorGeneration) return null
        committing = true
        try {
            if (!submit() || !available || generation != editorGeneration) return null
            val value = chord
            if (value == null) { releaseArmed(); return KeyboardCommit.Text }
            if (!begin(true)) return null
            var i = 0
            while (i < value.length) {
                val scan = charToScan(value[i])
                if (scan != 0) { tap(scan); i++ } else {
                    val start = i++
                    while (i < value.length && charToScan(value[i]) == 0) i++
                    if (available) text(token, value.substring(start, i))
                }
            }
            end()
            return KeyboardCommit.Chord
        } finally { committing = false; chord = null }
    }
}
