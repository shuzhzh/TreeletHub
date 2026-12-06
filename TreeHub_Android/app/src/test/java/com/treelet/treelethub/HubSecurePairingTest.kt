package com.treelet.treelethub

import com.treelet.treelethub.hub.HubSecurePairing
import com.treelet.treelethub.hub.HubWireCodec
import com.treelet.treelethub.hub.HubWireEnvelope
import com.treelet.treelethub.hub.HubWireOps
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class HubSecurePairingTest {
    @Test
    fun proofIsStableAndBoundToNonce() {
        val a = HubSecurePairing.proof("123456", "server", "client", "abcd")
        val b = HubSecurePairing.proof("123456", "server", "client", "abcd")
        val c = HubSecurePairing.proof("123456", "server", "other", "abcd")
        assertEquals(a, b)
        assertTrue(a.length == 64)
        assertFalse(a == c)
    }

    @Test
    fun pairEnvelopeDoesNotRequirePinOnWire() {
        val env = HubWireEnvelope(
            op = HubWireOps.pair,
            proof = "deadbeef",
            clientNonce = "nonce",
            deviceName = "Pixel",
        )
        val line = HubWireCodec.encodeLine(env)
        assertFalse(line.contains("\"pin\""))
        val decoded = HubWireCodec.decodeLine(line)
        assertEquals("deadbeef", decoded.proof)
        assertEquals(null, decoded.pin)
    }
}
