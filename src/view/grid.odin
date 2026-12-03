// The text view agents read: one character per pixel, x/y rulers, a legend.
// Keys come from doc.palette_keys, the same table the drawing language uses,
// so a grid can be copied, edited and sent back with `grid X Y ... end`.
package view

import "core:fmt"
import "core:strings"
import "../doc"

// '.' is transparent. Palette colours use their palette key; colours not in
// the palette (blends, semi-transparent results) get the next free key and
// are marked in the legend: they can be read but not written back.
// `bare`: rows only, no rulers or legend (ready to paste into a grid block).
grid :: proc(spr: ^doc.Sprite, rgba: []u8, bare := false) -> string {
	w, h := spr.w, spr.h
	keys := doc.palette_keys(spr)
	key_of := make(map[[4]u8]u8, context.temp_allocator)
	palette_index := make(map[[4]u8]int, context.temp_allocator)
	used: [256]bool
	for i in 0 ..< len(doc.KEYS) do used[doc.KEYS[i]] = keys.index_of[doc.KEYS[i]] >= 0
	ti := int(spr.transparent_index)
	if spr.mode == .Indexed && ti < len(doc.KEYS) do used[doc.KEYS[ti]] = true // '0' would read as "index 0"
	for e, i in spr.palette {
		k, ok := keys.key_of[i]
		if !ok || e.rgba in key_of do continue
		key_of[e.rgba] = k
		palette_index[e.rgba] = i
	}

	b := strings.builder_make()
	pad := len(fmt.tprint(h - 1))
	if !bare {
		fmt.sbprintfln(&b, "%dx%d", w, h)
		margin := strings.repeat(" ", pad + 1, context.temp_allocator)
		if w > 10 {
			strings.write_string(&b, margin)
			for x in 0 ..< w do strings.write_byte(&b, '0' + u8(x / 10 % 10) if x % 10 == 0 else ' ')
			strings.write_byte(&b, '\n')
		}
		strings.write_string(&b, margin)
		for x in 0 ..< w do strings.write_byte(&b, '0' + u8(x % 10))
		strings.write_byte(&b, '\n')
	}

	shown := make([dynamic][4]u8, context.temp_allocator) // legend order
	next_key := 0
	too_many := false
	for y in 0 ..< h {
		if !bare do fmt.sbprintf(&b, "%*d ", pad, y)
		for x in 0 ..< w {
			i := (y * w + x) * 4
			c := [4]u8{rgba[i], rgba[i + 1], rgba[i + 2], rgba[i + 3]}
			if c[3] == 0 {
				strings.write_byte(&b, '.')
				continue
			}
			k, ok := key_of[c]
			if !ok {
				for next_key < len(doc.KEYS) && used[doc.KEYS[next_key]] do next_key += 1
				if next_key < len(doc.KEYS) {
					k = doc.KEYS[next_key]
					used[k] = true
				} else {
					k = '?'
					too_many = true
				}
				key_of[c] = k
			}
			if !slice_has(shown[:], c) do append(&shown, c)
			strings.write_byte(&b, k)
		}
		strings.write_byte(&b, '\n')
	}
	if bare do return strings.to_string(b)

	for c, n in shown {
		k := key_of[c]
		if k == '?' do continue
		fmt.sbprintf(&b, "%s%c=#%02x%02x%02x", " " if n > 0 else "", k, c[0], c[1], c[2])
		if c[3] != 255 do fmt.sbprintf(&b, "%02x", c[3])
		if i, ok := palette_index[c]; ok {
			fmt.sbprintf(&b, "[%d]", i)
		} else {
			strings.write_string(&b, "(not in palette)")
		}
	}
	if len(shown) > 0 do strings.write_byte(&b, '\n')
	if too_many do strings.write_string(&b, "'?' = more colours than keys; look at the PNG instead\n")
	return strings.to_string(b)
}

@(private)
slice_has :: proc(s: [][4]u8, c: [4]u8) -> bool {
	for v in s do if v == c do return true
	return false
}
