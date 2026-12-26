package com.motionplay.phone

import org.junit.Assert.assertEquals
import org.junit.Test

class TvLinkTest {
    @Test
    fun noSenderIsSearching() {
        assertEquals(TvLink.SEARCHING, tvLink(hasSender = false, manual = true, msSinceBeacon = 100))
    }

    @Test
    fun savedAddressWithoutBeaconIsWaiting() {
        assertEquals(TvLink.WAITING, tvLink(hasSender = true, manual = false, msSinceBeacon = null))
        assertEquals(TvLink.WAITING, tvLink(hasSender = true, manual = false, msSinceBeacon = 6_000))
    }

    @Test
    fun recentBeaconIsConnected() {
        assertEquals(TvLink.CONNECTED, tvLink(hasSender = true, manual = false, msSinceBeacon = 1_200))
    }

    @Test
    fun typedAddressIsTrustedWithoutBeacons() {
        assertEquals(TvLink.CONNECTED, tvLink(hasSender = true, manual = true, msSinceBeacon = null))
    }
}
