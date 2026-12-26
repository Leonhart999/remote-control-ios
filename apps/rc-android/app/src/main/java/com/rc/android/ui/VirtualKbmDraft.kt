package com.rc.android.ui

import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import com.rc.android.input.*
import com.rc.android.nativebridge.RcNative
import java.io.ByteArrayOutputStream
import java.util.zip.GZIPInputStream
import java.util.zip.GZIPOutputStream

internal data class KbmSnap(val x: Float, val y: Float, val guideX: Float?, val guideY: Float?)

/** One UI owner/orientation. The Rust slot owns selection, normalization and all undo/redo steps. */
internal class KbmDraft(
    private val token: Long,
    private val portrait: Boolean,
    private val dispatch: (String) -> String = RcNative::dispatchJson,
) {
    private var view by mutableStateOf<KbmEditorReply?>(null)
    private var savedTimeline: String? = null

    val ready get() = view != null
    val controls get() = view!!.controls!!
    val selectedId get() = view!!.selection
    val selected get() = controls.find { it.id == selectedId }
    val canUndo get() = view!!.canUndo!!
    val canRedo get() = view!!.canRedo!!

    private fun call(kind: String, vararg args: Pair<String, Any?>): KbmEditorReply {
        val req = mapOf("op" to "vkbm_edit", "token" to token, "portrait" to portrait,
            "action" to mapOf("kind" to kind, *args))
        return VirtualKbmCoreCodec.parseEditorReply(KbmJson(dispatch(json(req))).parse() as Map<*, *>)
    }

    private fun change(kind: String, vararg args: Pair<String, Any?>) {
        view = call(kind, *args).takeIf { it.ok }
    }

    fun open(initial: List<KbmControl>) {
        val timeline = savedTimeline
        if (timeline == null) change("open", "controls" to initial.map(VirtualKbmCoreCodec::controlFields))
        else {
            val steps = KbmJson(timeline).parse() as Map<*, *>
            change("restore", "history" to steps["history"], "index" to steps["index"])
            savedTimeline = null
        }
    }

    fun close() { call("close"); view = null }
    fun select(id: String?) = change("select", "id" to id)
    fun undo() = change("undo")
    fun redo() = change("redo")
    fun addControl(type: KbmControlType) = change("add", "control" to type.wire)
    fun cloneSelected() = change("clone")
    fun deleteSelected() = change("delete")
    fun cycleMode(id: String) = change("cycle", "id" to id)
    fun update(control: KbmControl) = change("update", "control" to VirtualKbmCoreCodec.controlFields(control))
    fun setScale(id: String, scale: Float, width: Float, height: Float) =
        change("resize", "id" to id, "scale" to scale, "size_dp" to listOf(width, height))
    fun moveControl(id: String, x: Float, y: Float, width: Float, height: Float) =
        change("move", "id" to id, "position" to listOf(x, y), "size_dp" to listOf(width, height))
    fun snap(id: String, x: Float, y: Float, widthDp: Float, heightDp: Float): KbmSnap? {
        val reply = call("snap_preview", "id" to id, "position" to listOf(x, y), "size_dp" to listOf(widthDp, heightDp))
        val (sx, sy) = reply.position ?: return null
        return KbmSnap(sx, sy, reply.guides?.first, reply.guides?.second)
    }

    companion object {
        fun saver(token: Long, portrait: Boolean, profileId: String, device: String?, dispatch: (String) -> String = RcNative::dispatchJson) =
            listSaver<KbmDraft, Any>(
                save = { draft ->
                    val timeline = draft.savedTimeline ?: draft.call("export").timelineJson ?: return@listSaver emptyList()
                    val bytes = ByteArrayOutputStream()
                    GZIPOutputStream(bytes).bufferedWriter().use { it.write(timeline) }
                    listOf(token, portrait, profileId, device.orEmpty(), bytes.toByteArray())
                },
                restore = { saved ->
                    if (saved.take(4) != listOf(token, portrait, profileId, device.orEmpty())) null
                    else KbmDraft(token, portrait, dispatch).apply {
                        savedTimeline = GZIPInputStream((saved[4] as ByteArray).inputStream()).bufferedReader().use { it.readText() }
                    }
                },
            )
    }
}

@Composable
internal fun rememberKbmDraft(token: Long, portrait: Boolean, profile: KbmProfile, device: String?): KbmDraft {
    val draft = rememberSaveable(token, portrait, profile.id, device, saver = KbmDraft.saver(token, portrait, profile.id, device)) {
        KbmDraft(token, portrait)
    }
    DisposableEffect(draft) {
        draft.open(profile.layouts.forOrientation(portrait))
        onDispose { draft.close() }
    }
    return draft
}
