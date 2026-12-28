package com.rc.android.state

import com.rc.android.model.EasyTierPeer
import com.rc.android.model.EasyTierPublicPeer
import com.rc.android.model.EasyTierRoom
import com.rc.android.nativebridge.EasyTierRooms
import com.rc.android.nativebridge.RoomInputError
import com.rc.android.nativebridge.toRoomJson
import com.rc.android.ui.EasyTierDraftState
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class EasyTierRoomsTest {
    private val pin = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="
    private val peer = EasyTierPeer("tcp://example.test:1", pin)
    private val relay = EasyTierPeer("udp://relay.test:443", pin)
    private val room = EasyTierRoom("房间", "dummy", listOf(peer, EasyTierPeer("tcp://unkeyed.test:2")), true, relay)
    private val encoded = "rcet1:fixture"
    private val spec = """{"name":"房间","secret":"dummy","secure_mode":true,"relay_peer":{"uri":"udp://relay.test:443","public_key":"$pin"},"peers":[{"uri":"tcp://example.test:1","public_key":"$pin"},{"uri":"tcp://unkeyed.test:2","public_key":null}]}"""

    @Test fun mapsFullRpcObjectsWithoutEncodingOrDroppingPins() {
        val calls = mutableListOf<String>()
        val rpc = EasyTierRooms { wire ->
            val req = JSONObject(wire)
            val op = req.getString("op")
            calls += op
            when (op) {
                "public_peers" -> """{"ok":true,"peers":[{"id":"t","uri":"tcp://example.test:1","label_zh":"测试","label_en":"Test"}]}"""
                "decode_room" -> {
                    assertEquals(encoded, req.getString("code"))
                    """{"ok":true,"room":$spec}"""
                }
                "parse_room_peers" -> {
                    assertEquals(peer.line, req.getJSONArray("peers").getString(0))
                    """{"ok":true,"peers":${JSONObject(spec).getJSONArray("peers")}}"""
                }
                "normalize_room", "encode_room" -> {
                    val body = req.getJSONObject("room")
                    assertEquals(room.name, body.getString("name"))
                    assertEquals(room.password, body.getString("secret"))
                    assertTrue(body.getBoolean("secure_mode"))
                    assertEquals(relay.uri, body.getJSONObject("relay_peer").getString("uri"))
                    assertEquals(pin, body.getJSONObject("relay_peer").getString("public_key"))
                    assertEquals(pin, body.getJSONArray("peers").getJSONObject(0).getString("public_key"))
                    assertTrue(body.getJSONArray("peers").getJSONObject(1).isNull("public_key"))
                    if (op == "normalize_room") """{"ok":true,"room":$spec}""" else """{"ok":true,"code":"$encoded"}"""
                }
                else -> error("unexpected op: $op")
            }
        }
        assertEquals(listOf(EasyTierPublicPeer(peer.uri, "测试", "Test")), rpc.publicPeers())
        assertEquals(room, rpc.decode(encoded))
        assertEquals(room.peers, rpc.parsePeers(room.peers.map { it.line }))
        assertEquals(room, rpc.normalize(room))
        assertEquals(encoded, rpc.encode(room))
        assertEquals(listOf("public_peers", "decode_room", "parse_room_peers", "normalize_room", "encode_room"), calls)
    }

    @Test fun normalizeRefusesToDiscardOrChangeTheAuthorizedRelay() {
        for (changed in listOf(null, relay.copy(publicKey = null), relay.copy(uri = "udp://other.test:443"))) {
            val reply = JSONObject().put("ok", true).put("room", room.copy(relayPeer = changed).toRoomJson())
            val rpc = EasyTierRooms { reply.toString() }
            assertEquals("unsupported_relay", assertThrows(RoomInputError::class.java) { rpc.normalize(room) }.field)
        }
    }

    @Test fun absentOrNullRelayIsDirectOnlyAndUnpinnedRelayIsPreserved() {
        val direct = room.copy(relayPeer = null)
        val json = direct.toRoomJson()
        assertFalse(json.has("relay_peer"))
        val rpc = EasyTierRooms { JSONObject().put("ok", true).put("room", json).toString() }
        assertEquals(direct, rpc.decode(encoded))
        json.put("relay_peer", JSONObject.NULL)
        assertEquals(direct, rpc.decode(encoded))

        val unpinned = relay.copy(publicKey = null)
        json.put("relay_peer", room.copy(relayPeer = unpinned).toRoomJson().getJSONObject("relay_peer"))
        assertEquals(unpinned, rpc.decode(encoded)?.relayPeer)
    }

    @Test fun encodeErrorIsVisibleAndDoesNotMutateLocalRoom() {
        val rpc = EasyTierRooms { """{"ok":false,"field":"code","error":"room code exceeds the 512-character QR limit"}""" }
        val long = room.copy(name = "资料".repeat(400))
        assertNull(rpc.decode("invalid"))
        assertEquals("code", assertThrows(RoomInputError::class.java) { rpc.encode(long) }.field)
        assertEquals(2, long.toRoomJson().getJSONArray("peers").length())
    }

    @Test fun keyedPresetRemainsCustomAndClearingItDoesNotRepopulatePublicPeers() {
        val draft = EasyTierDraftState(listOf(EasyTierPublicPeer(peer.uri, "测试", "Test")))
        draft.syncFromRoom(room)
        assertTrue(draft.secureMode)
        assertEquals(relay.line, draft.relayPeer)
        assertTrue(draft.selectedPublic.isEmpty())
        assertEquals(room.peers.map { it.line }, draft.peerLines())
        draft.customPeers = ""
        assertTrue(draft.peerLines().isEmpty())
        draft.syncFromRoom(null)
        assertFalse(draft.secureMode)
        assertEquals("", draft.relayPeer)
        assertEquals(listOf(peer.uri), draft.peerLines())
    }
}
