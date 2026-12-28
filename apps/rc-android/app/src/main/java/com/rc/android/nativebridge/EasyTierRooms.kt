package com.rc.android.nativebridge

import com.rc.android.model.EasyTierPeer
import com.rc.android.model.EasyTierPublicPeer
import com.rc.android.model.EasyTierRoom
import org.json.JSONArray
import org.json.JSONObject

internal class RoomInputError(val field: String) : IllegalArgumentException(field)

internal fun EasyTierRoom.toRoomJson() = JSONObject().put("name", name).put("secret", password)
    .put("secure_mode", secureMode).put("peers", JSONArray().apply {
        peers.forEach { put(JSONObject().put("uri", it.uri).put("public_key", it.publicKey ?: JSONObject.NULL)) }
    })

private fun JSONArray.roomPeers() = List(length()) { i ->
    val p = getJSONObject(i)
    EasyTierPeer(p.getString("uri"), if (p.isNull("public_key")) null else p.getString("public_key"))
}

private fun JSONObject.room() = EasyTierRoom(getString("name"), getString("secret"),
    getJSONArray("peers").roomPeers(), getBoolean("secure_mode"))

/** Stateless pre-init operations. Rust owns validation, normalization and the exchange format. */
internal class EasyTierRooms(private val dispatch: (String) -> String) {
    private fun call(op: String, fields: JSONObject.() -> Unit = {}): JSONObject {
        val reply = JSONObject(dispatch(JSONObject().put("op", op).apply(fields).toString()))
        if (!reply.getBoolean("ok")) throw RoomInputError(reply.getString("field"))
        return reply
    }

    fun publicPeers(): List<EasyTierPublicPeer> {
        val peers = call("public_peers").getJSONArray("peers")
        return List(peers.length()) { i -> peers.getJSONObject(i).let {
            EasyTierPublicPeer(it.getString("uri"), it.getString("label_zh"), it.getString("label_en"))
        } }
    }

    fun decode(code: String): EasyTierRoom? = try {
        call("decode_room") { put("code", code) }.getJSONObject("room").room()
    } catch (_: RoomInputError) { null }

    fun parsePeers(lines: List<String>) =
        call("parse_room_peers") { put("peers", JSONArray(lines)) }.getJSONArray("peers").roomPeers()

    fun normalize(room: EasyTierRoom) =
        call("normalize_room") { put("room", room.toRoomJson()) }.getJSONObject("room").room()

    fun encode(room: EasyTierRoom): String =
        call("encode_room") { put("room", room.toRoomJson()) }.getString("code")
}
