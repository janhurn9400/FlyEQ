package io.github.janhurn9400.flyeq.race

import io.github.janhurn9400.flyeq.race.PopupLayout.Item
import io.github.janhurn9400.flyeq.race.PopupLayout.Size
import io.github.janhurn9400.flyeq.race.PopupLayout.Widget
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.random.Random

/** Whatever is moved, resized or added: no widget is lost, overlaps another or leaves the card. */
class PopupLayoutTest {
    private fun check(l: PopupLayout) {
        assertTrue("$l", l.rows in PopupLayout.MIN_ROWS..PopupLayout.MAX_ROWS)
        l.items.forEachIndexed { n, i ->
            assertTrue("$l", i.x >= 0 && i.y >= 0 && i.right <= l.columns && i.bottom <= l.rows && i.size in i.widget.sizes)
            assertTrue("$l", l.items.drop(n + 1).none { it.overlaps(i) || it.widget == i.widget })
        }
        assertEquals(l, PopupLayout.decode(l.encode()))
    }

    @Test fun sizesAreOnTheGrid() = Widget.entries.forEach { w ->
        assertEquals(w.sizes, w.sizes.distinct())
        assertTrue(w.name, w.sizes.all { it.w in 1..PopupLayout.MAX_COLUMNS && it.h in 1..3 })
        assertEquals("the biggest first, after the usual one", w.sizes.drop(1), w.sizes.drop(1).sortedByDescending { it.w * it.h })
    }

    @Test fun templatesAreValid() = PopupLayout.TEMPLATES.forEach(::check)

    @Test fun anyRowOfChangesStaysValid() {
        val r = Random(7)
        repeat(300) {
            var l = PopupLayout.TEMPLATES.random(r)
            repeat(40) {
                val w = Widget.entries.random(r)
                val before = l.items.size
                val next = when (r.nextInt(8)) {
                    7 -> l.withColumns(r.nextInt(2, 9)).also { assertEquals(before, it.items.size) }
                    5 -> l.resizeTo(w, r.nextFloat() * 6, r.nextFloat() * 4, r.nextBoolean())?.also { assertEquals(before, it.items.size) }
                    6 -> l.insert(w, r.nextFloat() * 5 - 0.5f, r.nextFloat() * 9 - 1)?.also { assertEquals(before + 1, it.items.size) }
                    0 -> l.add(w)?.also { assertEquals(before + 1, it.items.size) }
                    1 -> l.resize(w, w.sizes.random(r))?.also { assertEquals(before, it.items.size) }
                    2 -> l.withRows(r.nextInt(0, 12)).also { assertEquals(before, it.items.size) }
                    3 -> if (r.nextInt(3) == 0) l.remove(w) else null
                    else -> l.move(w, r.nextInt(-2, 7), r.nextInt(-2, 9))?.also { assertEquals(before, it.items.size) }
                }
                if (next != null) { check(next); l = next }
            }
        }
    }

    @Test fun theWayInIsKept() {
        for (e in PopupEntrance.Preset.entries.map { it.entrance } + PopupEntrance(-90, 15, true, PopupEntrance.From.SIDE, 45, 80, 12)) {
            assertEquals(e, e.checked)
            val l = PopupLayout.STANDARD.copy(entrance = e)
            check(l)
            assertEquals(e, l.move(Widget.PICTURE, 0, 3)!!.withColumns(6).withRows(7).without(Widget.NAME).entrance)
        }
        assertEquals("the standard one is not written", PopupLayout.STANDARD.encode(), PopupLayout.STANDARD.copy(entrance = PopupEntrance.STANDARD).encode())
        assertEquals("presets differ", PopupEntrance.Preset.entries.size, PopupEntrance.Preset.entries.map { it.entrance }.distinct().size)
        fun read(part: String) = PopupLayout.decode("1;2;name,0,0,4,1;$part")!!.also { assertEquals(1, it.items.size) }.entrance
        assertEquals(PopupEntrance(360, 0, false, PopupEntrance.From.TOP, 30, 0, 70), read("in,9999,0,0,0,1,-5,900"))
        for (broken in listOf("in", "in,1,2", "in,1,2,0,9,100,0,30", "in,a,2,0,1,100,0,30", "in,1,2,0,1,100,0,30,4")) assertEquals(broken, PopupEntrance.STANDARD, read(broken))
    }

    @Test fun twoOfASizeSwap() {
        val l = PopupLayout.STANDARD.move(Widget.PICTURE, 0, 3)!!
        assertEquals(3, l.item(Widget.PICTURE)!!.y)
        assertEquals(1, l.item(Widget.BATTERY)!!.y)
        assertEquals(5, l.rows)
        val pair = PopupLayout(1, listOf(Item(Widget.NOISE, 0, 0, Size(2, 1)), Item(Widget.TIME, 2, 0, Size(2, 1))))
        assertEquals(2, pair.move(Widget.NOISE, 3, 0)!!.item(Widget.NOISE)!!.x)
        assertEquals(0, pair.move(Widget.NOISE, 3, 0)!!.item(Widget.TIME)!!.x)
    }

    @Test fun theCardGrowsOnlyWhenItMust() {
        assertEquals(6, PopupLayout.STANDARD.add(Widget.NOISE)!!.rows)
        assertEquals(6, PopupLayout.STANDARD.add(Widget.NOISE)!!.add(Widget.EQ)!!.rows)
        assertEquals("no smaller than its widgets", 5, PopupLayout.STANDARD.withRows(1).rows)
        assertEquals(PopupLayout.MAX_ROWS, PopupLayout.STANDARD.withRows(99).rows)
        val full = PopupLayout.STANDARD.add(Widget.NOISE)!!.resize(Widget.NOISE, Size(4, 1))!!.add(Widget.EQ)!!.resize(Widget.EQ, Size(4, 1))!!
        assertNull("no room left", full.add(Widget.TIME))
        assertNull("already there", full.add(Widget.EQ))
    }

    @Test fun draggedIn() {
        val between = PopupLayout.COMPACT.insert(Widget.NOISE, 1f, 1.5f)!!
        assertEquals(Item(Widget.NOISE, 0, 1, Size(2, 1)), between.item(Widget.NOISE))
        assertEquals("the battery makes room", 2, between.item(Widget.BATTERY)!!.y)
        assertEquals("below the last row the card grows", 2, PopupLayout.COMPACT.insert(Widget.TIME, 3f, 2.6f)!!.item(Widget.TIME)!!.y)
        assertNull(PopupLayout.COMPACT.insert(Widget.NAME, 1f, 1f))
    }

    @Test fun pulledToASize() {
        val l = PopupLayout.EVERYTHING
        assertEquals(Size(2, 1), l.resizeTo(Widget.EQ, 1.7f, 1.2f)!!.item(Widget.EQ)!!.size)
        val wide = l.resizeTo(Widget.EQ, 4f, 2f, leftwards = true)!!
        assertEquals("4 x 2 has no room on the full card, 4 x 1 has", Size(4, 1), wide.item(Widget.EQ)!!.size)
        assertEquals("the two small ones share the other row", wide.item(Widget.NOISE)!!.y, wide.item(Widget.TIME)!!.y)
        assertEquals(Size(3, 2), PopupLayout.STANDARD.resizeTo(Widget.PICTURE, 3.1f, 1.6f)!!.item(Widget.PICTURE)!!.size)
    }

    @Test fun widerAndBack() {
        val wide = PopupLayout.EVERYTHING.withColumns(6)
        assertEquals("what fills the width goes on doing so", Size(6, 1), wide.item(Widget.NAME)!!.size)
        assertEquals("the small ones stay", Item(Widget.EQ, 2, 5, Size(2, 2)), wide.item(Widget.EQ))
        check(wide)
        assertEquals(PopupLayout.EVERYTHING, wide.withColumns(4))
        assertEquals(6, PopupLayout.STANDARD.withColumns(99).columns)
        val gap = PopupLayout.decode("1;1x6;noise,0,0,2,1;time,3,0,2,1")!!
        assertEquals("empty columns go first", PopupLayout.decode("1;1;noise,0,0,2,1;time,2,0,2,1"), gap.withColumns(4))
        val row = PopupLayout.decode("1;1x6;noise,0,0,2,1;time,2,0,2,1;eq,4,0,2,1")!!
        assertEquals("no room beside, so below", PopupLayout.decode("1;2;noise,0,0,2,1;time,2,0,2,1;eq,0,1,2,1"), row.withColumns(4))
        val five = PopupLayout.decode("1;1x6;eq,1,0,5,1")!!
        assertEquals("too wide, so it shrinks", Item(Widget.EQ, 0, 0, Size(4, 1)), five.withColumns(4).item(Widget.EQ))
    }

    @Test fun aSmallerCardUsesItsGaps() {
        val top = PopupLayout.decode("1;6;picture,0,2,4,2;battery,0,4,4,2")!!
        assertEquals("one empty row above", PopupLayout.decode("1;5;picture,0,1,4,2;battery,0,3,4,2"), top.withRows(5))
        assertEquals("both", PopupLayout.decode("1;4;picture,0,0,4,2;battery,0,2,4,2"), top.withRows(1))
        val between = PopupLayout.decode("1;5;name,0,0,4,1;battery,0,3,4,2")!!
        assertEquals(PopupLayout.decode("1;3;name,0,0,4,1;battery,0,1,4,2"), between.withRows(3))
        val beside = PopupLayout.decode("1;3;noise,0,0,2,1;name,0,1,4,1;time,2,2,2,1")!!
        assertEquals("into the gap beside another", PopupLayout.decode("1;2;noise,0,0,2,1;name,0,1,4,1;time,2,0,2,1"), beside.withRows(2))
        assertEquals("nothing moves without need", beside.items, beside.withRows(5).items)
    }

    @Test fun pulledToTheLeft() {
        val l = PopupLayout.decode("1;2;name,2,0,2,1;battery,0,1,4,1")!!
        assertEquals(Item(Widget.NAME, 0, 0, Size(4, 1)), l.resizeTo(Widget.NAME, 3.8f, 1f, leftwards = true)!!.item(Widget.NAME))
        assertEquals(Item(Widget.NAME, 1, 0, Size(3, 1)), l.resizeTo(Widget.NAME, 3.2f, 1f, leftwards = true)!!.item(Widget.NAME))
        assertEquals("no room on the right", l, l.resizeTo(Widget.NAME, 4f, 1f))
        val beside = PopupLayout.decode("1;2;time,0,0,2,1;name,2,0,2,1;battery,0,1,4,1")!!.resizeTo(Widget.NAME, 4f, 1f, leftwards = true)!!
        assertEquals("the one beside it moves down", 2, beside.item(Widget.TIME)!!.y)
    }

    @Test fun withoutAWidgetTheseEarbudsDoNotHave() {
        val l = PopupLayout.decode("1;4;name,0,0,4,1;level,0,1,4,1;battery,0,2,4,2")!!
        assertEquals(PopupLayout.decode("1;3;name,0,0,4,1;battery,0,1,4,2"), l.without(Widget.LEVEL))
        assertEquals(PopupLayout.STANDARD, PopupLayout.STANDARD.without(Widget.LEVEL))
    }

    @Test fun readsOnlyWhatFits() {
        assertNull(PopupLayout.decode(null)); assertNull(PopupLayout.decode("")); assertNull(PopupLayout.decode("2;5")); assertNull(PopupLayout.decode("1;x"))
        val l = PopupLayout.decode("1;3;name,0,0,4,1;future,0,1,2,1;battery,0,0,4,1;noise,3,1,2,1;time,0,2,9,9;eq,2,1,2,2;eq,0,1,2,1;picture,0")!!
        assertEquals(listOf(Widget.NAME, Widget.EQ), l.items.map { it.widget })
        check(l)
    }
}
