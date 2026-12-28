package com.rc.android.state

import com.rc.android.input.VirtualKbmStoreTest.FakeSharedPreferences
import com.rc.android.model.EasyTierRoom
import com.rc.android.model.EasyTierPeer
import com.rc.android.nativebridge.toRoomJson
import java.util.Base64
import javax.crypto.KeyGenerator
import org.junit.Assert.*
import org.junit.Test

class EasyTierRoomStoreTest {
    private val prefs = FakeSharedPreferences()
    private fun testKey() = KeyGenerator.getInstance("AES").run { init(256); generateKey() }
    private val key = testKey()
    private val store = EasyTierRoomStore(prefs) { key }
    // 379 ASCII JSON bytes => 506 unpadded base64url bytes + the 6-byte prefix.
    private val emptyNameJson = """{"n":"","s":"test-only","p":["tcp://x:1"]}"""
    private val room = EasyTierRoom("a".repeat(379 - emptyNameJson.length), "test-only", listOf(EasyTierPeer("tcp://x:1")))
    private val code = "rcet1:" + Base64.getUrlEncoder().withoutPadding()
        .encodeToString(emptyNameJson.replace("\"\"", "\"${room.name}\"").toByteArray())
    private val json = room.toRoomJson().toString()
    private fun decode(value: String) = room.takeIf { value == code || value == json }

    @Test fun fullLengthCodeRoundTripsWithFreshIvAndSurvivesDisable() {
        assertEquals(512, code.length)
        store.save(json, true)
        val first = prefs.getString("et_room_enc", null)!!
        store.save(json, true)
        val second = prefs.getString("et_room_enc", null)!!
        assertNotEquals(first, second)
        assertFalse(prefs.contains("et_room"))
        store.save(null, false)
        assertEquals(second, prefs.getString("et_room_enc", null))
        assertEquals(room, store.load { assertEquals(json, it); decode(it) })
        assertFalse(prefs.getBoolean("et_enabled", true))
    }

    @Test fun migratesPlaintextBeforeRemovalAndLeavesEnabledAlone() {
        prefs.edit().putString("et_room", code).putBoolean("et_enabled", true).commit()
        assertEquals(room, store.load { assertEquals(code, it); decode(it) })
        assertTrue(prefs.contains("et_room_enc"))
        assertFalse(prefs.contains("et_room"))
        assertTrue(prefs.getBoolean("et_enabled", false))
        assertEquals(room, EasyTierRoomStore(prefs) { key }.load { assertEquals(json, it); decode(it) })
    }

    @Test fun whenBothExistOnlyValidCiphertextIsAuthoritative() {
        store.save(code, false)
        prefs.edit().putString("et_room", "stale fixture").commit()
        assertEquals(room, store.load(::decode))
        assertEquals(room, store.load { assertEquals(json, it); decode(it) })
        assertFalse(prefs.contains("et_room"))
        prefs.edit().putString("et_room_enc", "not a ciphertext").putString("et_room", code).commit()
        assertThrows(IllegalArgumentException::class.java) { store.load(::decode) }
        assertEquals(code, prefs.getString("et_room", null))
    }

    @Test fun failedReadbackOrFailedCommitDoesNotRemoveLegacy() {
        prefs.edit().putString("et_room", code).commit()
        prefs.commitsSucceed = false
        assertThrows(IllegalStateException::class.java) { store.load(::decode) }
        assertFalse(prefs.contains("et_room_enc"))
        assertEquals(code, prefs.getString("et_room", null))
        prefs.commitsSucceed = true
        val unreadable = EasyTierRoomStore(prefs) { create -> if (create) key else testKey() }
        assertThrows(javax.crypto.AEADBadTagException::class.java) { unreadable.load(::decode) }
        assertEquals(code, prefs.getString("et_room", null))
        assertEquals(room, store.load(::decode))
        assertFalse(prefs.contains("et_room"))
    }

    @Test fun failedSavePropagatesAndClearRemovesOnlyPluginState() {
        prefs.commitsSucceed = false
        assertThrows(IllegalStateException::class.java) { store.save(code, true) }
        prefs.commitsSucceed = true
        store.save(code, true)
        prefs.edit().putString("et_room", code).putString("other", "keep").commit()
        store.clear()
        assertEquals(setOf("other"), prefs.all.keys)
        assertNull(store.load(::decode))
    }

    @Test fun unicodeLongRoomWithPinsAndSecureModeRoundTrips() {
        val long = EasyTierRoom("室".repeat(300), "试验🔒", listOf(
            EasyTierPeer("tcp://node.example:1", "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="),
            EasyTierPeer("wss://other.example:443/ws"),
        ), true)
        val full = long.toRoomJson().toString()
        assertTrue(full.toByteArray().size > 512)
        store.save(full, true)
        assertEquals(long, store.load { assertEquals(full, it); long })
        assertFalse(prefs.getString("et_room_enc", null)!!.contains(long.password))
    }
}
