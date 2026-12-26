package com.motionplay.phone

/**
 * The four bytes of a dotted IPv4 address, or null. Never does a lookup, so it is safe on the
 * main thread. Rejects leading zeros (may be read as octal) and the "any" and broadcast addresses.
 */
fun parseIpv4(text: String): ByteArray? {
    val parts = text.trim().split('.')
    if (parts.size != 4) return null
    val values = parts.map { p ->
        if (p.isEmpty() || p.length > 3 || p.any { it !in '0'..'9' }) return null
        if (p.length > 1 && p[0] == '0') return null
        p.toInt().takeIf { it in 0..255 } ?: return null
    }
    if (values.all { it == 0 } || values.all { it == 255 }) return null
    return ByteArray(4) { values[it].toByte() }
}
