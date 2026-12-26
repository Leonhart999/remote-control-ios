package com.rc.android.model

import com.rc.android.ui.shortRelayHost
import com.rc.android.ui.statusText
import org.json.JSONException
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class RelaySettingsTest {
    @Test fun readsEnabledCountSeparatelyFromRowsAndPreservesNullableValues() {
        val snapshot = JSONObject("""
            {"public_relays":false,"relay_probe_running":true,"own_relay_count":1,"own_relays":[
                {"url":"https://a.invalid","host":"a.invalid","enabled":true,"primary":true,
                 "state":"pdown","rtt_ms":0,"via":"b.invalid","pending_remove":false},
                {"url":"https://b.invalid","host":"b.invalid","enabled":false,"primary":false,
                 "state":"off","rtt_ms":null,"via":null,"pending_remove":true}]}
        """)
        assertEquals(RelaySettings(false, true, 1, listOf(
            OwnRelay("https://a.invalid", "a.invalid", true, true, RelayState.PDOWN, 0L, "b.invalid", false),
            OwnRelay("https://b.invalid", "b.invalid", false, false, RelayState.OFF, null, null, true),
        )), RelaySettings.fromSnapshot(snapshot))
    }

    @Test fun emptySnapshotMatchesInitialState() {
        assertEquals(RelaySettings(), RelaySettings.fromSnapshot(JSONObject("""
            {"public_relays":true,"relay_probe_running":false,"own_relay_count":0,"own_relays":[]}
        """)))
    }

    @Test fun statusTextUsesTheDesktopLatencyRulesAndNeverSuffixesOff() {
        val relay = OwnRelay("https://a.invalid", "a.invalid", true, false, RelayState.ON, null, null, false)
        assertEquals("Primary · Connected", relay.copy(state = RelayState.HOME).statusText(false))
        assertEquals("已连接 · 1 ms", relay.copy(rttMs = 0).statusText(true))
        assertEquals("首选不可用，备选 b · 超时",
            relay.copy(state = RelayState.PDOWN, via = "b.invalid").statusText(true))
        assertEquals("Primary unavailable · Timed out", relay.copy(state = RelayState.PDOWN).statusText(false))
        assertEquals("未连接 · 超时", relay.copy(state = RelayState.DOWN).statusText(true))
        assertEquals("List sync failed", relay.copy(state = RelayState.FAIL).statusText(false))
        assertEquals("正在连接… · 测速中…", relay.copy(state = RelayState.WAIT).statusText(true))
        assertEquals("Disabled", relay.copy(state = RelayState.OFF, rttMs = 42).statusText(false))
    }

    @Test fun shortRelayHostKeepsSubdomainOrRawIp() {
        assertEquals("home-relay", shortRelayHost("home-relay.example.com"))
        assertEquals("203.0.113.7", shortRelayHost("203.0.113.7"))
        assertEquals("2001:db8::7", shortRelayHost("[2001:db8::7]"))
    }

    @Test fun legacySnapshotIsNotTreatedAsAnEnabledConfiguration() {
        assertThrows(JSONException::class.java) {
            RelaySettings.fromSnapshot(JSONObject("""{"own_relay_count":0,"own_relays":[]}"""))
        }
    }
}
