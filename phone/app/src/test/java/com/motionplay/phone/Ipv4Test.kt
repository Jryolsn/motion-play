package com.motionplay.phone

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertNull
import org.junit.Test

class Ipv4Test {
    @Test
    fun rejectsInvalidAddresses() {
        for (text in listOf("192.168.1.256", "1.2.3", "a.b.c.d", "", "192.168.1.08", "1.2.3.4.5", "1..2.3", "0.0.0.0", "255.255.255.255", "-1.2.3.4", "1.2.3.4 5")) {
            assertNull(text, parseIpv4(text))
        }
    }

    @Test
    fun acceptsValidAddresses() {
        assertArrayEquals(byteArrayOf(192.toByte(), 168.toByte(), 1, 20), parseIpv4("192.168.1.20"))
        assertArrayEquals(byteArrayOf(10, 0, 0, 1), parseIpv4(" 10.0.0.1 "))
        assertArrayEquals(byteArrayOf(255.toByte(), 0, 0, 0), parseIpv4("255.0.0.0"))
    }
}
