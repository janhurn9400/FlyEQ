package io.github.janhurn9400.flyeq.race

import kotlin.math.roundToInt

/**
 * What stands where on the battery pop-up: widgets of fixed sizes on a grid of [columns] columns and [rows] rows. Every
 * change gives a valid layout back (nothing overlaps, nothing outside) or null when it does not fit. Unknown widgets of
 * a newer version are left out when reading.
 */
data class PopupLayout(val rows: Int, val items: List<Item>, val columns: Int = MIN_COLUMNS, val entrance: PopupEntrance = PopupEntrance.STANDARD) {
    data class Size(val w: Int, val h: Int)

    /**
     * Each at most once on a card. [usual]: what a new one gets if there is room; [other]: the widths for each height,
     * from one row on.
     */
    enum class Widget(val key: String, usual: Size, vararg other: IntRange) {
        NAME("name", Size(4, 1), 1..6, 1..6),
        PICTURE("picture", Size(4, 2), 1..6, 1..6, 1..6),
        BATTERY("battery", Size(4, 2), 1..6, 1..6, 1..1),
        NOISE("noise", Size(2, 1), 1..6, 1..6),
        EQ("eq", Size(2, 1), 1..6, 1..6, 3..6),
        TIME("time", Size(2, 1), 1..6, 1..6),
        /** The transparency level as a slider, which needs two columns. */
        LEVEL("level", Size(4, 1), 2..6, 2..6);

        /** The usual one, then the others from big to small. */
        val sizes: List<Size> = listOf(usual) +
            other.flatMapIndexed { h, widths -> widths.map { Size(it, h + 1) } }.filter { it != usual }.sortedByDescending { it.w * it.h }
        val tallest: Int get() = sizes.maxOf { it.h }
        val narrowest: Int get() = sizes.minOf { it.w }
    }

    data class Item(val widget: Widget, val x: Int, val y: Int, val size: Size) {
        val right get() = x + size.w
        val bottom get() = y + size.h
        fun overlaps(o: Item) = x < o.right && o.x < right && y < o.bottom && o.y < bottom
    }

    /** The lowest row in use. */
    val used: Int get() = items.maxOfOrNull { it.bottom } ?: 0
    fun item(widget: Widget): Item? = items.firstOrNull { it.widget == widget }
    val missing: List<Widget> get() = Widget.entries.filter { item(it) == null }

    /**
     * As close to [n] rows as the widgets allow. A smaller card first loses its empty rows, wherever they are; if that is
     * not enough the widgets move up into the gaps, in reading order.
     */
    fun withRows(n: Int): PopupLayout {
        val wanted = n.coerceIn(MIN_ROWS, MAX_ROWS)
        if (wanted >= used) return copy(rows = wanted)
        var l = this
        for (y in used - 1 downTo 0) if (l.used > wanted && l.items.none { y in it.y until it.bottom })
            l = l.copy(items = l.items.map { if (it.y > y) it.copy(y = it.y - 1) else it })
        for (rows in wanted until l.used) pack(l.items, emptyList(), rows, columns)?.let { return copy(rows = rows, items = inOrder(it)) }
        return l.copy(rows = maxOf(l.used, MIN_ROWS))
    }

    /**
     * As close to [n] columns as the widgets allow. What fills the whole width goes on doing so. A narrower card first loses
     * its empty columns; if that is not enough, what is too wide shrinks and everything is placed anew, further down if needed.
     */
    fun withColumns(n: Int): PopupLayout {
        val wanted = n.coerceIn(MIN_COLUMNS, MAX_COLUMNS)
        fun fill(i: Item, width: Int) = Size(width, i.size.h).takeIf { it in i.widget.sizes }?.let { i.copy(x = 0, size = it) }
        val (full, others) = items.partition { it.size.w == columns && fill(it, wanted) != null }
        if (wanted >= columns) return copy(columns = wanted, items = inOrder(others + full.map { fill(it, wanted)!! }))
        for (c in wanted until columns) {
            val wide = full.map { fill(it, c) ?: it }
            var rest = others
            for (x in columns - 1 downTo 0) if (rest.any { it.right > c } && rest.none { x in it.x until it.right })
                rest = rest.map { if (it.x > x) it.copy(x = it.x - 1) else it }
            if (rest.none { it.right > c }) return copy(columns = c, items = inOrder(rest + wide))
            val narrow = others.map { i -> if (i.size.w <= c) i else i.copy(size = i.widget.sizes.filter { it.w <= c && it.h <= i.size.h }.maxBy { it.h * 10 + it.w }) }
            pack(narrow + wide, emptyList(), MAX_ROWS, c)?.let { return copy(columns = c, items = inOrder(it)).fitted() }
        }
        return this
    }

    private fun fitted() = copy(rows = maxOf(rows, used))

    /** Without a widget these earbuds have no use for, and without the rows it leaves empty. */
    fun without(widget: Widget): PopupLayout {
        val gone = item(widget) ?: return this
        val left = remove(widget)
        return left.withRows(rows - (gone.y until gone.bottom).count { y -> left.items.none { y in it.y until it.bottom } })
    }

    private fun inOrder(placed: List<Item>) = items.map { i -> placed.first { it.widget == i.widget } }

    /** To the cell nearest to ([x], [y]) on the card; what stands there makes room. */
    fun move(widget: Widget, x: Int, y: Int): PopupLayout? {
        val old = item(widget) ?: return null
        return put(old.copy(x = x.coerceIn(0, columns - old.size.w), y = y.coerceIn(0, maxOf(0, rows - old.size.h))), old)
    }

    fun resize(widget: Widget, size: Size): PopupLayout? {
        val old = item(widget)?.takeIf { size in widget.sizes && size.w <= columns } ?: return null
        return put(old.copy(x = old.x.coerceAtMost(columns - size.w), y = old.y.coerceAtMost(MAX_ROWS - size.h), size = size), old)
    }

    /** To the allowed size closest to [w] × [h] cells that finds room. The left edge stays, or with [leftwards] the right one. */
    fun resizeTo(widget: Widget, w: Float, h: Float, leftwards: Boolean = false): PopupLayout? {
        val old = item(widget) ?: return null
        return widget.sizes.filter { it.w <= if (leftwards) old.right else columns - old.x }
            .sortedBy { (it.w - w) * (it.w - w) + (it.h - h) * (it.h - h) }
            .firstNotNullOfOrNull { put(old.copy(x = if (leftwards) old.right - it.w else old.x, y = old.y.coerceAtMost(MAX_ROWS - it.h), size = it), old) }
    }

    /** A new one with its middle at ([x], [y]), in the first of its sizes that finds room; what stands there makes room. */
    fun insert(widget: Widget, x: Float, y: Float): PopupLayout? {
        if (item(widget) != null) return null
        return widget.sizes.filter { it.w <= columns }.firstNotNullOfOrNull { s ->
            put(Item(widget, (x - s.w / 2f).roundToInt().coerceIn(0, columns - s.w), (y - s.h / 2f).roundToInt().coerceIn(0, minOf(rows, MAX_ROWS - s.h)), s), null)
        }
    }

    /** At the first free place, in the first of its sizes that fits; the card grows if needed. */
    fun add(widget: Widget): PopupLayout? {
        if (item(widget) != null) return null
        // Rather a smaller one on the card as it is than a taller card.
        // But not the smallest: that one is to be chosen.
        val now = widget.sizes.filter { it.w * it.h > 1 && it.w * it.h <= maxOf(widget.sizes[0].w * widget.sizes[0].h, 2) }
        val place = now.firstNotNullOfOrNull { free(widget, it, items, rows, columns) } ?: widget.sizes.firstNotNullOfOrNull { free(widget, it, items, MAX_ROWS, columns) }
        return place?.let { with(items + it) }
    }

    fun remove(widget: Widget): PopupLayout = copy(items = items.filter { it.widget != widget })

    private fun with(list: List<Item>) = copy(items = list).fitted()

    private fun put(new: Item, old: Item?): PopupLayout? {
        val placed = pushAside(new, old) ?: pack(items.filter { it.widget != new.widget }, listOf(new), MAX_ROWS, columns) ?: return null
        // In the old order, so the same card always is the same value.
        return with(inOrder(placed) + if (old == null) listOf(new) else emptyList())
    }

    /** [new] and all others, moving only those that are in its way. */
    private fun pushAside(new: Item, old: Item?): List<Item>? {
        val placed = items.filter { it.widget != new.widget && !it.overlaps(new) }.toMutableList().also { it += new }
        for (pushed in items.filter { it.widget != new.widget && it.overlaps(new) }) {
            // The place that just became free first, so two widgets of a size swap.
            val swapped = old?.let { pushed.copy(x = it.x.coerceAtMost(columns - pushed.size.w), y = it.y) }
            placed += swapped?.takeIf { s -> s.bottom <= rows && placed.none { it.overlaps(s) } }
                ?: free(pushed.widget, pushed.size, placed, MAX_ROWS, columns) ?: return null
        }
        return placed
    }

    fun encode(): String = (listOf("$VERSION", if (columns == MIN_COLUMNS) "$rows" else "${rows}x$columns") + items.map { "${it.widget.key},${it.x},${it.y},${it.size.w},${it.size.h}" } +
        // Older versions skip a part they do not know.
        listOfNotNull(entrance.takeIf { it != PopupEntrance.STANDARD }?.encode())).joinToString(";")

    companion object {
        const val MIN_COLUMNS = 4
        const val MAX_COLUMNS = 6
        const val MIN_ROWS = 1
        const val MAX_ROWS = 7
        private const val VERSION = 1

        private fun free(widget: Widget, size: Size, taken: List<Item>, rows: Int, columns: Int): Item? {
            for (y in 0..rows - size.h) for (x in 0..columns - size.w) {
                val i = Item(widget, x, y, size)
                if (taken.none { it.overlaps(i) }) return i
            }
            return null
        }

        /** Everything anew around [fixed], in reading order, each at the first free place. Null: more than [rows] rows. */
        private fun pack(items: List<Item>, fixed: List<Item>, rows: Int, columns: Int): List<Item>? {
            val placed = fixed.toMutableList()
            for (i in items.sortedWith(compareBy({ it.y }, { it.x }))) placed += free(i.widget, i.size, placed, rows, columns) ?: return null
            return placed
        }

        private fun of(vararg items: Item) = PopupLayout(items.maxOf { it.bottom }, items.toList())

        val STANDARD = of(Item(Widget.NAME, 0, 0, Size(4, 1)), Item(Widget.PICTURE, 0, 1, Size(4, 2)), Item(Widget.BATTERY, 0, 3, Size(4, 2)))
        val COMPACT = of(Item(Widget.NAME, 0, 0, Size(4, 1)), Item(Widget.BATTERY, 0, 1, Size(4, 1)))
        val EVERYTHING = of(Item(Widget.NAME, 0, 0, Size(4, 1)), Item(Widget.PICTURE, 0, 1, Size(4, 2)), Item(Widget.BATTERY, 0, 3, Size(4, 2)),
            Item(Widget.NOISE, 0, 5, Size(2, 1)), Item(Widget.TIME, 0, 6, Size(2, 1)), Item(Widget.EQ, 2, 5, Size(2, 2)))
        val TEMPLATES = listOf(STANDARD, COMPACT, EVERYTHING)

        /** Null for anything that is no layout; single items that do not fit are left out. */
        fun decode(text: String?): PopupLayout? {
            val parts = text?.split(';') ?: return null
            if (parts.size < 2 || parts[0] != "$VERSION") return null
            // Rows, or rows x columns on a wider card.
            val grid = parts[1].split('x').map { it.toIntOrNull() ?: return null }
            val rows = grid[0].coerceIn(MIN_ROWS, MAX_ROWS)
            val columns = (grid.getOrNull(1) ?: MIN_COLUMNS).coerceIn(MIN_COLUMNS, MAX_COLUMNS)
            val items = mutableListOf<Item>()
            for (part in parts.drop(2)) {
                val f = part.split(',')
                val widget = Widget.entries.firstOrNull { it.key == f[0] } ?: continue
                val n = f.drop(1).mapNotNull(String::toIntOrNull).takeIf { it.size == 4 } ?: continue
                val i = Item(widget, n[0], n[1], Size(n[2], n[3]))
                val inside = i.size in widget.sizes && i.x >= 0 && i.y >= 0 && i.right <= columns && i.bottom <= MAX_ROWS
                if (inside && items.none { it.widget == widget || it.overlaps(i) }) items += i
            }
            return PopupLayout(maxOf(rows, items.maxOfOrNull { it.bottom } ?: 0), items, columns, parts.firstNotNullOfOrNull(PopupEntrance::decode) ?: PopupEntrance.STANDARD)
        }
    }
}
