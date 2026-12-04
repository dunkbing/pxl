// Checks for the faults agents can't see in their own output: stray pixels, too many
// colours, near-duplicate colours, pixels that shimmer between frames, feet leaving
// the ground, soft alpha. Findings are hints (an eye or a glint is a deliberate lone
// pixel), printed after every eval and by `pxl lint`.
package lint

import "core:fmt"
import "core:slice"
import "../doc"
import "../view"

MAX_SHOWN :: 4 // coordinates listed per finding

check :: proc(spr: ^doc.Sprite) -> [dynamic]string {
	out := make([dynamic]string, context.temp_allocator)
	n := len(spr.frames)
	if n == 0 do return out
	w, h := spr.w, spr.h
	frames := make([][]u8, n, context.temp_allocator)
	for f in 0 ..< n do frames[f] = view.composite(spr, f)

	// colours used, against a budget for the sprite's size (research: 16 px 4-8, 32 px 8-16...)
	used := make(map[[4]u8]int, context.temp_allocator)
	soft := 0
	for img in frames do for i in 0 ..< w * h {
		a := img[i * 4 + 3]
		if a == 0 do continue
		if a != 255 do soft += 1
		used[{img[i * 4], img[i * 4 + 1], img[i * 4 + 2], 255}] += 1
	}
	side := max(w, h)
	budget := 8 if side <= 16 else 16 if side <= 32 else 24 if side <= 48 else 32
	if len(used) > budget {
		append(&out, fmt.tprintf("colours: %d used, about %d is plenty at %dx%d (merge near-duplicates, drop a ramp step)", len(used), budget, w, h))
	}

	// near-duplicates: two colours a viewer can't tell apart
	cols := make([dynamic][4]u8, context.temp_allocator)
	for c in used do append(&cols, c)
	slice.sort_by(cols[:], proc(a, b: [4]u8) -> bool {return transmute(u32)a < transmute(u32)b})
	dups := make([dynamic]string, context.temp_allocator)
	for i in 0 ..< len(cols) do for j in i + 1 ..< len(cols) {
		a, b := cols[i], cols[j]
		d := max(abs(int(a[0]) - int(b[0])), abs(int(a[1]) - int(b[1])), abs(int(a[2]) - int(b[2])))
		if d <= 8 do append(&dups, fmt.tprintf("#%02x%02x%02x~#%02x%02x%02x", a[0], a[1], a[2], b[0], b[1], b[2]))
	}
	if len(dups) > 0 do append(&out, fmt.tprintf("near-duplicate colours (read as one): %s", join_some(dups[:])))

	if soft > 0 do append(&out, fmt.tprintf("%d semi-transparent pixels: they read as blur at 1x", soft))

	// orphans: a pixel with no same-colour neighbour in any of the 8 directions (diagonal
	// contact counts: a 1 px outline steps diagonally). One line for all frames.
	lone_total := 0
	first_frame := -1
	first_lone := make([dynamic]string, context.temp_allocator)
	per_frame := make([dynamic]string, context.temp_allocator)
	for img, f in frames {
		count := 0
		for y in 0 ..< h do for x in 0 ..< w {
			i := (y * w + x) * 4
			if img[i + 3] == 0 do continue
			c := [4]u8{img[i], img[i + 1], img[i + 2], img[i + 3]}
			connected := false
			for dy in -1 ..= 1 do for dx in -1 ..= 1 do if (dx != 0 || dy != 0) && same(img, w, h, x + dx, y + dy, c) do connected = true
			if connected do continue
			count += 1
			if first_frame < 0 || first_frame == f {
				first_frame = f
				append(&first_lone, fmt.tprintf("(%d,%d)", x, y))
			}
		}
		lone_total += count
		if count > 0 do append(&per_frame, fmt.tprintf("f%d:%d", f, count))
	}
	if lone_total > 0 {
		frames_note := fmt.tprintf(" (%s)", join_some(per_frame[:])) if n > 1 else ""
		append(&out, fmt.tprintf("lone pixels%s, frame %d: %s; keep eyes and glints, merge or delete the rest", frames_note, first_frame, join_some(first_lone[:])))
	}
	if n < 2 do return out

	// boiling: a layer that changes by only a few pixels between frames (loop seam included)
	for l, li in spr.layers {
		if l.kind != .Normal do continue
		for f in 0 ..< n {
			g := (f + 1) % n
			if g == f || (g == 0 && n == 2) do continue
			diff := make([dynamic]string, context.temp_allocator)
			for y in 0 ..< h do for x in 0 ..< w {
				if doc.pixel_at(spr, li, f, x, y) != doc.pixel_at(spr, li, g, x, y) do append(&diff, fmt.tprintf("(%d,%d)", x, y))
			}
			if len(diff) >= 1 && len(diff) <= 3 {
				append(&out, fmt.tprintf("layer '%s' frame %d->%d: only %d px change %s: shimmer? (copy unchanged parts exactly)", l.name, f, g, len(diff), join_some(diff[:])))
			}
		}
	}

	// baseline: the lowest opaque row per frame
	lows := make([]int, n, context.temp_allocator)
	differ := false
	for img, f in frames {
		lows[f] = -1
		for y := h - 1; y >= 0 && lows[f] < 0; y -= 1 do for x in 0 ..< w do if img[(y * w + x) * 4 + 3] != 0 {
			lows[f] = y
			break
		}
		if lows[f] != lows[0] do differ = true
	}
	if differ do append(&out, fmt.tprintf("lowest row per frame %v: feet off the ground? (fine for flying or jumping)", lows))
	return out
}

same :: proc(img: []u8, w, h, x, y: int, c: [4]u8) -> bool {
	if x < 0 || y < 0 || x >= w || y >= h do return false
	i := (y * w + x) * 4
	return img[i] == c[0] && img[i + 1] == c[1] && img[i + 2] == c[2] && img[i + 3] == c[3]
}

join_some :: proc(items: []string) -> string {
	shown := items[:min(len(items), MAX_SHOWN)]
	s := ""
	for it, i in shown do s = fmt.tprintf("%s%s%s", s, " " if i > 0 else "", it)
	if len(items) > MAX_SHOWN do s = fmt.tprintf("%s +%d more", s, len(items) - MAX_SHOWN)
	return s
}

// The block printed after an eval: "" when nothing was found.
report :: proc(spr: ^doc.Sprite) -> string {
	found := check(spr)
	if len(found) == 0 do return ""
	s := "check:\n"
	for f in found do s = fmt.tprintf("%s  %s\n", s, f)
	return s
}
