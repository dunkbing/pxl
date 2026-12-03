// Shapes as masks. A Mask covers the whole canvas, one bool per pixel, so
// shapes combine with plain set operations and stay valid as named regions.
// ponytail: canvas-sized []bool (512x512 = 256 KB); switch to bitsets or
// bounding-box masks if huge canvases show up.
package raster

Mask :: struct {
	w, h: int,
	bits: []bool,
}

make_mask :: proc(w, h: int, allocator := context.allocator) -> Mask {
	return {w = w, h = h, bits = make([]bool, w * h, allocator)}
}

// Ordered dithering: keep the pixels of `m` where the 4x4 Bayer threshold is
// below `level` (0..16): 8 is a 50% checker-like pattern, 4 is 25%.
BAYER4 :: [4][4]int{{0, 8, 2, 10}, {12, 4, 14, 6}, {3, 11, 1, 9}, {15, 7, 13, 5}}

bayer :: proc(m: Mask, level: int) {
	b := BAYER4
	for y in 0 ..< m.h do for x in 0 ..< m.w {
		if b[y % 4][x % 4] >= level do m.bits[y * m.w + x] = false
	}
}

checker :: proc(m: Mask, odd := false) {
	for y in 0 ..< m.h do for x in 0 ..< m.w {
		if ((x + y) % 2 == 1) != odd do m.bits[y * m.w + x] = false
	}
}

// Out-of-canvas pixels are silently dropped, so shapes can hang off the edge.
set :: proc(m: Mask, x, y: int) {
	if x >= 0 && y >= 0 && x < m.w && y < m.h do m.bits[y * m.w + x] = true
}

get :: proc(m: Mask, x, y: int) -> bool {
	return x >= 0 && y >= 0 && x < m.w && y < m.h && m.bits[y * m.w + x]
}

hline :: proc(m: Mask, x0, x1, y: int) {
	for x in min(x0, x1) ..= max(x0, x1) do set(m, x, y)
}

rect :: proc(m: Mask, x, y, w, h: int, filled := true) {
	if w <= 0 || h <= 0 do return
	for yy in y ..< y + h {
		if filled || yy == y || yy == y + h - 1 {
			hline(m, x, x + w - 1, yy)
		} else {
			set(m, x, yy)
			set(m, x + w - 1, yy)
		}
	}
}

// Bresenham: one pixel per step along the major axis, no doubled corners.
// Always drawn top to bottom, so a line is the same pixels whichever end it
// starts from, and mirrored lines come out mirrored.
line :: proc(m: Mask, x0, y0, x1, y1: int) {
	x0, y0, x1, y1 := x0, y0, x1, y1
	if y0 > y1 || (y0 == y1 && x0 > x1) do x0, y0, x1, y1 = x1, y1, x0, y0
	dx, dy := abs(x1 - x0), -abs(y1 - y0)
	sx := 1 if x0 < x1 else -1
	sy := 1 if y0 < y1 else -1
	err := dx + dy
	for {
		set(m, x0, y0)
		if x0 == x1 && y0 == y1 do break
		e2 := 2 * err
		if e2 >= dy {
			err += dy
			x0 += sx
		}
		if e2 <= dx {
			err += dx
			y0 += sy
		}
	}
}

// Ellipse inscribed in the box (x, y, w, h); even and odd sizes both work.
// Alois Zingl's rasteriser ("A Rasterizing Algorithm for Drawing Curves", 2012),
// the same family Aseprite's ellipse tool uses.
ellipse :: proc(m: Mask, x, y, w, h: int, filled := true) {
	if w <= 0 || h <= 0 do return
	x0, y0, x1, y1 := x, y, x + w - 1, y + h - 1
	a, b := x1 - x0, y1 - y0
	b1 := b & 1
	dx := 4 * (1 - a) * b * b
	dy := 4 * (b1 + 1) * a * a
	err := dx + dy + b1 * a * a
	y0 += (b + 1) / 2
	y1 = y0 - b1
	a8 := 8 * a * a
	b8 := 8 * b * b

	plot4 :: proc(m: Mask, x0, x1, y0, y1: int, filled: bool) {
		if filled {
			hline(m, x0, x1, y0)
			hline(m, x0, x1, y1)
		} else {
			set(m, x1, y0); set(m, x0, y0); set(m, x0, y1); set(m, x1, y1)
		}
	}
	for x0 <= x1 {
		plot4(m, x0, x1, y0, y1, filled)
		e2 := 2 * err
		if e2 <= dy {
			y0 += 1
			y1 -= 1
			dy += a8
			err += dy
		}
		if e2 >= dx || 2 * err > dy {
			x0 += 1
			x1 -= 1
			dx += b8
			err += dx
		}
	}
	for y0 - y1 < b { // flat ellipses (w <= 2) stop early: finish the tips
		plot4(m, x0 - 1, x1 + 1, y0, y1, filled)
		y0 += 1
		y1 -= 1
	}
}

circle :: proc(m: Mask, cx, cy, r: int, filled := true) {
	ellipse(m, cx - r, cy - r, 2 * r + 1, 2 * r + 1, filled)
}

// Polygon through `pts`. Filled: pixels whose centre is inside (even-odd),
// plus the outline so thin slivers never vanish.
polygon :: proc(m: Mask, pts: [][2]int, filled := true) {
	n := len(pts)
	if n == 0 do return
	for i in 0 ..< n {
		a, b := pts[i], pts[(i + 1) % n]
		line(m, a.x, a.y, b.x, b.y)
	}
	if !filled || n < 3 do return
	xs := make([dynamic]f64, 0, n, context.temp_allocator)
	for y in 0 ..< m.h {
		cy := f64(y) + 0.5
		clear(&xs)
		for i in 0 ..< n {
			a, b := pts[i], pts[(i + 1) % n]
			ay, by := f64(a.y) + 0.5, f64(b.y) + 0.5
			if (ay <= cy) == (by <= cy) do continue // edge doesn't cross this row
			t := (cy - ay) / (by - ay)
			append(&xs, f64(a.x) + 0.5 + t * f64(b.x - a.x))
		}
		// insertion sort: a handful of crossings per row
		for i in 1 ..< len(xs) {
			for j := i; j > 0 && xs[j - 1] > xs[j]; j -= 1 do xs[j - 1], xs[j] = xs[j], xs[j - 1]
		}
		for i := 0; i + 1 < len(xs); i += 2 {
			for x in max(0, int(xs[i])) ..< min(m.w, int(xs[i + 1] + 0.5)) {
				if f64(x) + 0.5 >= xs[i] && f64(x) + 0.5 <= xs[i + 1] do set(m, x, y)
			}
		}
	}
}

// 4-connected region of pixels for which `same(x, y)` holds, starting at (x, y).
flood :: proc(m: Mask, x, y: int, same: proc(data: rawptr, x, y: int) -> bool, data: rawptr) {
	if x < 0 || y < 0 || x >= m.w || y >= m.h do return
	stack := make([dynamic][2]int, context.temp_allocator)
	append(&stack, [2]int{x, y})
	for len(stack) > 0 {
		p := pop(&stack)
		if p.x < 0 || p.y < 0 || p.x >= m.w || p.y >= m.h do continue
		if get(m, p.x, p.y) || !same(data, p.x, p.y) do continue
		set(m, p.x, p.y)
		append(&stack, [2]int{p.x + 1, p.y}, [2]int{p.x - 1, p.y}, [2]int{p.x, p.y + 1}, [2]int{p.x, p.y - 1})
	}
}

// --- set operations, in place on `dst` ---

add :: proc(dst, src: Mask) {
	for v, i in src.bits do dst.bits[i] ||= v
}

intersect :: proc(dst, src: Mask) {
	for v, i in src.bits do dst.bits[i] &&= v
}

subtract :: proc(dst, src: Mask) {
	for v, i in src.bits do if v do dst.bits[i] = false
}

invert :: proc(m: Mask) {
	for &v in m.bits do v = !v
}

// Pixels just outside `m`: 4-neighbours, or 8 with `corners`.
outline :: proc(m: Mask, corners := false) -> Mask {
	out := make_mask(m.w, m.h)
	for y in 0 ..< m.h do for x in 0 ..< m.w {
		if get(m, x, y) do continue
		hit := get(m, x - 1, y) || get(m, x + 1, y) || get(m, x, y - 1) || get(m, x, y + 1)
		if corners do hit ||= get(m, x - 1, y - 1) || get(m, x + 1, y - 1) || get(m, x - 1, y + 1) || get(m, x + 1, y + 1)
		if hit do set(out, x, y)
	}
	return out
}

// Pixels of `m` that touch the outside (its 1-pixel inner border).
edge :: proc(m: Mask) -> Mask {
	out := make_mask(m.w, m.h)
	for y in 0 ..< m.h do for x in 0 ..< m.w {
		if get(m, x, y) && !(get(m, x - 1, y) && get(m, x + 1, y) && get(m, x, y - 1) && get(m, x, y + 1)) {
			set(out, x, y)
		}
	}
	return out
}

// Smallest box holding every set pixel; ok = false for an empty mask.
bbox :: proc(m: Mask) -> (x, y, w, h: int, ok: bool) {
	x0, y0, x1, y1 := m.w, m.h, -1, -1
	for yy in 0 ..< m.h do for xx in 0 ..< m.w {
		if !m.bits[yy * m.w + xx] do continue
		x0, y0 = min(x0, xx), min(y0, yy)
		x1, y1 = max(x1, xx), max(y1, yy)
	}
	if x1 < 0 do return
	return x0, y0, x1 - x0 + 1, y1 - y0 + 1, true
}

// Pixel-perfect cleanup of 1 px lines: drop the corner of every L-shaped double, so a
// diagonal steps 1-1-1 instead of a 2 px staircase. A pixel goes when it has a horizontal
// and a vertical neighbour whose shared diagonal is empty (an L, not the corner of a filled
// area), and its remaining neighbours still touch each other without it.
thin :: proc(m: Mask) {
	for y in 0 ..< m.h do for x in 0 ..< m.w {
		if !get(m, x, y) do continue
		l_corner := false
		for dy in ([2]int{-1, 1}) do for dx in ([2]int{-1, 1}) {
			if get(m, x + dx, y) && get(m, x, y + dy) && !get(m, x + dx, y + dy) do l_corner = true
		}
		if l_corner && ring_connected(m, x, y) do m.bits[y * m.w + x] = false
	}
}

// Whether the set 8-neighbours of (x, y) form one 8-connected group without (x, y).
@(private)
ring_connected :: proc(m: Mask, x, y: int) -> bool {
	pts: [8][2]int
	n := 0
	for dy in -1 ..= 1 do for dx in -1 ..= 1 {
		if (dx != 0 || dy != 0) && get(m, x + dx, y + dy) {
			pts[n] = {dx, dy}
			n += 1
		}
	}
	if n == 0 do return false
	seen: [8]bool
	stack: [8]int
	seen[0], stack[0] = true, 0
	top, reached := 1, 1
	for top > 0 {
		top -= 1
		a := pts[stack[top]]
		for i in 0 ..< n {
			b := pts[i]
			if seen[i] || abs(a.x - b.x) > 1 || abs(a.y - b.y) > 1 do continue
			seen[i] = true
			stack[top] = i
			top += 1
			reached += 1
		}
	}
	return reached == n
}
