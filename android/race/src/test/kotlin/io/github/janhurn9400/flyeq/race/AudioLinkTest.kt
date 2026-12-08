package io.github.janhurn9400.flyeq.race

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** Codec and build queries, same vectors as RaceKit (shared/fixtures/sdk-queries.json, real AB1571AM answers). */
class AudioLinkTest {
    private val dir = File(System.getProperty("fixtures") ?: "../../shared/fixtures")
    private val fixture = Json.parseToJsonElement(File(dir, "sdk-queries.json").readText()).jsonObject

    private fun bytes(hex: String) = ByteArray(hex.length / 2) { hex.substring(it * 2, it * 2 + 2).toInt(16).toByte() }

    @Test fun requestsAndGuard() {
        val r = fixture["requests"]!!.jsonObject
        assertArrayEquals(bytes(r["audioLink"]!!.jsonPrimitive.content), FlyccCommand.requestAudioLink())
        assertArrayEquals(bytes(r["buildInfo"]!!.jsonPrimitive.content), FlyccCommand.requestBuildInfo())
        assertTrue(OutgoingGuard.check(FlyccCommand.requestAudioLink()).allowed)
        assertTrue(OutgoingGuard.check(FlyccCommand.requestBuildInfo()).allowed)
        assertFalse(OutgoingGuard.check(RaceFrame.encode(RaceType.COMMAND, RaceID.AUDIO_LINK, byteArrayOf(0))).allowed)
        assertFalse(OutgoingGuard.check(RaceFrame.encode(RaceType.COMMAND, RaceID.BUILD_INFO, byteArrayOf(0))).allowed)
    }

    @Test fun audioLink() {
        for (c in fixture["audioLink"]!!.jsonArray.map { it.jsonObject }) {
            val name = c["name"]!!.jsonPrimitive.content
            val link = AudioLink.parse(bytes(c["payload"]!!.jsonPrimitive.content))
            val e = c["expect"]!!
            if (e is JsonNull) { assertNull(name, link); continue }
            val x = e.jsonObject
            assertNotNull(name, link)
            assertEquals(name, x["codec"]!!.jsonPrimitive.content, link!!.codecName)
            assertEquals(name, x["bitRate"]!!.jsonPrimitive.int, link.bitRate)
            assertEquals(name, x["latency"]!!.jsonPrimitive.int, link.latency)
            assertEquals(name, x["summary"]!!.jsonPrimitive.content, link.summary)
        }
    }

    @Test fun buildInfo() {
        for (c in fixture["buildInfo"]!!.jsonArray.map { it.jsonObject }) {
            val name = c["name"]!!.jsonPrimitive.content
            val info = BuildInfo.parse(bytes(c["payload"]!!.jsonPrimitive.content))
            val e = c["expect"]!!
            if (e is JsonNull) { assertNull(name, info); continue }
            val x = e.jsonObject
            assertNotNull(name, info)
            assertEquals(name, x["board"]!!.jsonPrimitive.content, info!!.board)
            assertEquals(name, x["sdk"]!!.jsonPrimitive.content, info.sdk)
            assertEquals(name, x["buildTime"]!!.jsonPrimitive.content, info.buildTime)
            assertEquals(name, x["summary"]!!.jsonPrimitive.content, info.summary)
        }
    }
}
