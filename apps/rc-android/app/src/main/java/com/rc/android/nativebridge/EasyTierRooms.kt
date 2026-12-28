package com.rc.android.nativebridge

import com.rc.android.model.EasyTierPeer
import com.rc.android.model.EasyTierPublicPeer
import com.rc.android.model.EasyTierRoom
import org.json.JSONArray
import org.json.JSONObject

internal class RoomInputError(val field: String) : IllegalArgumentException(field)

private fun EasyTierPeer.toJson() = JSONObject().put("uri", uri).put("public_key", publicKey ?: JSONObject.NULL)

internal fun EasyTierRoom.toRoomJson() = JSONObject().put("name", name).put("secret", password)
    .put("secure_mode", secureMode).put("peers", JSONArray(peers.map { it.toJson() }))
    .put("relay_peer", relayPeer?.toJson())

private fun JSONObject.peer() =
    EasyTierPeer(getString("uri"), if (isNull("public_key")) null else getString("public_key"))

private fun JSONArray.roomPeers() = List(length()) { getJSONObject(it).peer() }

private fun JSONObject.room() = EasyTierRoom(getString("name"), getString("secret"),
    getJSONArray("peers").roomPeers(), getBoolean("secure_mode"),
    if (isNull("relay_peer")) null else getJSONObject("relay_peer").peer())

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
        call("normalize_room") { put("room", room.toRoomJson()) }.getJSONObject("room").room().also {
            if (room.relayPeer != it.relayPeer) throw RoomInputError("unsupported_relay")
        }

    fun encode(room: EasyTierRoom): String =
        call("encode_room") { put("room", room.toRoomJson()) }.getString("code")
}
