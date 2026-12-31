package io.github.janhurn9400.flyeq.race

import io.github.janhurn9400.flyeq.race.SideCheck.*
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The help page's search and its check of the two sides. Mirror of RaceKit's HelpTopicTests and SideCheckTests. */
@OptIn(ExperimentalCoroutinesApi::class)
class HelpTopicTest {
    /** Nobody words a problem like the page does: most of what people type has to get there, not a chosen few. */
    @Test fun findsWhatPeopleSay() {
        val cases = Fixtures.json("help-topics.json").getValue("cases").jsonArray.map { it.jsonObject }.map { c ->
            c.getValue("text").jsonPrimitive.content to c.getValue("accepts").jsonArray.map { HelpTopic.of(it.jsonPrimitive.content)!! }
        }
        val (about, other) = cases.partition { it.second.isNotEmpty() }
        assertTrue(about.size > 120)
        fun share(list: List<Pair<String, List<HelpTopic>>>, ok: (List<HelpTopic>, List<HelpTopic>) -> Boolean) =
            list.count { (text, accepts) -> ok(HelpFinder.find(text).also { assertTrue(it.size <= 3 && it.toSet().size == it.size) }, accepts) }.toDouble() / list.size
        val first = share(about) { found, accepts -> found.firstOrNull() in accepts }
        val three = share(about) { found, accepts -> found.any { it in accepts } }
        val quiet = share(other) { found, _ -> found.isEmpty() }
        println("help search: first $first, among three $three, quiet $quiet")
        assertTrue("first: $first", first >= 0.9)
        assertTrue("among three: $three", three >= 0.97)
        assertTrue("not about headphones: $quiet", quiet >= 0.75)
    }

    @Test fun blamesTheCupOnlyAtTheVeryEnd() {
        fun ask(q: Question) = Next.Ask(q)
        var c = SideCheck()
        assertEquals(ask(Question.HEAR_LEFT), c.next); c = c.copy(left = Heard.LEFT)
        assertEquals(ask(Question.HEAR_RIGHT), c.next); c = c.copy(right = Heard.RIGHT)
        assertEquals(ask(Question.LOUDER), c.next); c = c.copy(louder = Louder.RIGHT)
        assertEquals(ask(Question.BALANCE), c.next); c = c.copy(balance = Balance.MIDDLE)
        assertEquals(ask(Question.ELSEWHERE), c.next); c = c.copy(elsewhere = Elsewhere.ALSO_THERE)
        assertEquals(ask(Question.TURNED), c.next)
        assertEquals(Next.Done(Verdict.QuietCup(Side.LEFT)), c.copy(turned = Turned.OTHER_EAR).next)
        assertEquals(Next.Done(Verdict.Ear), c.copy(turned = Turned.SAME_EAR).next)
        assertEquals(Next.Done(Verdict.Device), c.copy(elsewhere = Elsewhere.ONLY_HERE).next)
        assertEquals(Next.Done(Verdict.Balance), c.copy(balance = Balance.MOVED).next)
        assertEquals(Next.Done(Verdict.Fine), c.copy(louder = Louder.SAME).next)
    }

    @Test fun oneSideSilentAndChannels() {
        var c = SideCheck(left = Heard.NOWHERE, right = Heard.RIGHT)
        assertEquals(Next.Ask(Question.BALANCE), c.next); c = c.copy(balance = Balance.MIDDLE)
        assertEquals(Next.Ask(Question.ELSEWHERE), c.next)
        assertEquals(Next.Done(Verdict.SilentCup(Side.LEFT)), c.copy(elsewhere = Elsewhere.ALSO_THERE).next)
        assertEquals(Next.Done(Verdict.Unclear), c.copy(elsewhere = Elsewhere.UNSURE).next)
        assertEquals(Next.Done(Verdict.Swapped), SideCheck(Heard.RIGHT, Heard.LEFT).next)
        assertEquals(Next.Done(Verdict.Mono), SideCheck(Heard.BOTH, Heard.BOTH).next)
        assertEquals(Next.Done(Verdict.Silent), SideCheck(Heard.NOWHERE, Heard.NOWHERE).next)
    }

    /** Whatever else was answered: one "I don't know" and no ear cup is called broken. */
    @Test fun notKnowingNeverBlamesTheHeadphones() {
        for (l in Heard.entries) for (r in Heard.entries) for (o in Louder.entries) for (b in Balance.entries) for (e in Elsewhere.entries) for (t in Turned.entries) {
            val v = (SideCheck(l, r, o, b, e, t).next as Next.Done).verdict
            if (v is Verdict.QuietCup) assertTrue(l == Heard.LEFT && r == Heard.RIGHT && b == Balance.MIDDLE && e == Elsewhere.ALSO_THERE && t == Turned.OTHER_EAR)
            if (v is Verdict.SilentCup) assertTrue(b == Balance.MIDDLE && e == Elsewhere.ALSO_THERE)
        }
    }

    // ---- The two cups compared

    private fun compare(change: (DemoBuds) -> Unit = {}): SidesReport {
        var report: SidesReport? = null
        runTest {
            val dispatcher = StandardTestDispatcher(testScheduler)
            val scope = CoroutineScope(dispatcher + SupervisorJob())
            val buds = DemoBuds(scope, 20, "AB1562E").apply { targets = bytesOf(0, 0, 2, 8, 5, 7, 3, 5) }
            val list = bytesOf(2, 0, 1, 0, 0, 0, 0x60, 0xF2, 1, 0, 0, 0, 0x7C, 0xF2)
            for (bud in 0..1) for ((key, value) in listOf(0xF234 to list, 0xF260 to bytesOf(1, 2, 3), 0xF27C to bytesOf(4, 5, 6), MusicLimiter.NVKEY to bytesOf(7, 8, 9))) buds.store(key, value, bud)
            change(buds)
            val session = BudsSession(buds, scope, keepAliveMillis = 0, requestTimeoutMillis = 300, compute = dispatcher)
            testScheduler.runCurrent()
            session.refresh()
            val before = buds.written.size
            report = session.compareSides(5)
            // Reads only, straight and through the relay.
            for (frame in buds.written.drop(before)) {
                val p = RaceFrame.decodeOrNull(frame)!!
                val inner = if (p.id == RaceID.RELAY) RaceFrame.decodeOrNull(p.payload.copyOfRange(2, p.payload.size))!! else p
                assertTrue(inner.id == RaceID.TARGETS || inner.id == RaceID.NVKEY_READ)
            }
        }
        return report!!
    }

    @Test fun comparesTheCups() {
        val same = compare()
        assertTrue(SidesReport.Part.entries.all { same[it] == SidesReport.Finding.SAME } && same.isComplete && !same.isDifferent)
        val eq = compare { it.store(0xF27C, bytesOf(4, 5, 7), 1) }
        assertTrue(eq[SidesReport.Part.EQUALIZERS] == SidesReport.Finding.DIFFERENT && eq[SidesReport.Part.BASS_FIX] == SidesReport.Finding.SAME && eq.isDifferent)
        val fix = compare { it.store(MusicLimiter.NVKEY, bytesOf(0, 0, 0), 1) }
        assertTrue(fix[SidesReport.Part.BASS_FIX] == SidesReport.Finding.DIFFERENT && fix[SidesReport.Part.EQUALIZERS] == SidesReport.Finding.SAME)
        val one = compare { it.targets = bytesOf(0, 0) }
        assertTrue(one[SidesReport.Part.REACHABLE] == SidesReport.Finding.UNREAD && one[SidesReport.Part.EQUALIZERS] == null && one.isDifferent)
        assertFalse(one.isComplete)
    }

    @Test fun problemLinkKeepsWordsInTheirBlock() {
        val link = IssueLink.problem(" `left` is quiet ", "Max V3 TB", null, "1.0")
        assertEquals("Problem with Max V3 TB", link.title)
        assertTrue("```text\n'left' is quiet\n```" in link.body && link.url.startsWith(IssueLink.NEW_ISSUE))
    }
}
