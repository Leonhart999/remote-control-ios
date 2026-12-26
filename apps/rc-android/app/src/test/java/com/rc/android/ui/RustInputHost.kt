package com.rc.android.ui

import com.rc.android.input.KbmJson
import com.rc.android.input.json
import org.junit.Assert.*
import java.io.Closeable
import java.io.File

/** Local Rust reducers only. No engine, session, JNI library, socket or device. */
internal class RustInputHost : Closeable {
    private val process = ProcessBuilder("cargo", "run", "--quiet", "--offline", "--locked", "--manifest-path",
        File("src/test/core/Cargo.toml").absolutePath, "--target-dir", File("build/test-core").absolutePath)
        .redirectError(ProcessBuilder.Redirect.INHERIT).start()
    private val input = process.outputStream.bufferedWriter()
    private val output = process.inputStream.bufferedReader()

    fun dispatch(request: String): String {
        input.write(request); input.newLine(); input.flush()
        return checkNotNull(output.readLine()) { "Rust test host exited" }
    }
    fun request(op: String, vararg fields: Pair<String, Any?>) =
        KbmJson(dispatch(json(mapOf("op" to op, *fields)))).parse()
    override fun close() { input.close(); assertEquals(0, process.waitFor()) }
}

internal class KeyboardFixture(val rust: RustInputHost) {
    val edges = mutableListOf<Pair<Int, Boolean>>()
    val text = mutableListOf<String>()
    var allowed = true
    val token = 77L
    fun binding(mac: Boolean = true) = KeyboardBinding(token, { allowed }, rust::dispatch,
        { target, scan, down -> assertEquals(token, target); edges += scan to down },
        { target, s -> assertEquals(token, target); text += s }).also { assertTrue(it.setup(mac)) }
    fun tap(b: KeyboardBinding, scan: Int) = b.release(scan, false, b.press(scan)!!)
    fun nativeCommit(gen: Long, value: String) =
        rust.request("test_ime_commit", "token" to token, "generation" to gen, "text" to value) as Map<*, *>?
    fun deliver(b: KeyboardBinding, patch: Map<*, *>) {
        assertEquals("ime_chord_text", patch["op"])
        b.acceptChord((patch["token"] as Number).toLong(), (patch["generation"] as Number).toLong(), patch["text"] as String)
    }
}

internal fun withKeyboard(block: KeyboardFixture.() -> Unit) = RustInputHost().use {
    it.request("test_lock_state", "locked" to false)
    KeyboardFixture(it).block()
}
