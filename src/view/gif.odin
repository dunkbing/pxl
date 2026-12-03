// Animated GIF writer: GIF89a, one global palette, looping, LZW-compressed.
package view

import "core:fmt"

Gif_Frame :: struct {
	rgba:     []u8,
	delay_ms: int,
}

// Frames must all be w x h. Fully transparent pixels stay transparent;
// partial alpha is made opaque (GIF has 1-bit transparency).
// Fails if the frames use more than 255 colours (one index is transparency).
encode_gif :: proc(frames: []Gif_Frame, w, h: int) -> (out: []u8, err: string) {
	index_of := make(map[[3]u8]int, context.temp_allocator)
	palette := make([dynamic][3]u8, context.temp_allocator)
	append(&palette, [3]u8{0, 0, 0}) // 0 = transparent
	for f in frames {
		for i in 0 ..< w * h {
			px := f.rgba[i * 4:][:4]
			if px[3] == 0 do continue
			c := [3]u8{px[0], px[1], px[2]}
			if c in index_of do continue
			if len(palette) >= 256 do return nil, fmt.tprintf("more than 255 colours: GIF can't hold them (export PNG instead)")
			index_of[c] = len(palette)
			append(&palette, c)
		}
	}
	bits := 1
	for (1 << uint(bits)) < len(palette) do bits += 1

	buf := make([dynamic]u8)
	u16le :: proc(buf: ^[dynamic]u8, v: int) {append(buf, u8(v), u8(v >> 8))}
	append(&buf, ..transmute([]u8)string("GIF89a"))
	u16le(&buf, w)
	u16le(&buf, h)
	append(&buf, 0x80 | u8(bits - 1), 0, 0) // global colour table of 2^bits entries
	for i in 0 ..< 1 << uint(bits) {
		c := palette[i] if i < len(palette) else [3]u8{}
		append(&buf, c[0], c[1], c[2])
	}
	// NETSCAPE2.0: loop forever
	append(&buf, 0x21, 0xFF, 11)
	append(&buf, ..transmute([]u8)string("NETSCAPE2.0"))
	append(&buf, 3, 1, 0, 0, 0)

	indices := make([]u8, w * h, context.temp_allocator)
	for f in frames {
		for i in 0 ..< w * h {
			px := f.rgba[i * 4:][:4]
			indices[i] = 0 if px[3] == 0 else u8(index_of[{px[0], px[1], px[2]}])
		}
		// graphic control: dispose to background (so transparency doesn't smear), delay, transparent index 0
		append(&buf, 0x21, 0xF9, 4, (2 << 2) | 1)
		u16le(&buf, max(1, (f.delay_ms + 5) / 10))
		append(&buf, 0, 0)
		append(&buf, 0x2C)
		u16le(&buf, 0)
		u16le(&buf, 0)
		u16le(&buf, w)
		u16le(&buf, h)
		append(&buf, 0)
		min_code := max(2, bits)
		append(&buf, u8(min_code))
		lzw(&buf, indices, min_code)
	}
	append(&buf, 0x3B)
	return buf[:], ""
}

// GIF LZW: variable-width codes (min_code+1 .. 12 bits), LSB first,
// written in sub-blocks of up to 255 bytes. Resets the table when full.
@(private)
lzw :: proc(out: ^[dynamic]u8, data: []u8, min_code: int) {
	clear_code := 1 << uint(min_code)
	eoi := clear_code + 1
	block := make([dynamic]u8, context.temp_allocator)
	acc, nacc := 0, 0
	emit :: proc(block: ^[dynamic]u8, out: ^[dynamic]u8, acc, nacc: ^int, code, width: int) {
		acc^ |= code << uint(nacc^)
		nacc^ += width
		for nacc^ >= 8 {
			append(block, u8(acc^ & 0xFF))
			acc^ >>= 8
			nacc^ -= 8
			if len(block) == 255 {
				append(out, 255)
				append(out, ..block[:])
				clear(block)
			}
		}
	}

	table := make(map[int]int, 4096, context.temp_allocator) // (prefix << 8 | byte) -> code
	next_code := eoi + 1
	width := min_code + 1
	emit(&block, out, &acc, &nacc, clear_code, width)
	if len(data) > 0 {
		prefix := int(data[0])
		for i in 1 ..< len(data) {
			k := int(data[i])
			key := prefix << 8 | k
			if code, ok := table[key]; ok {
				prefix = code
				continue
			}
			emit(&block, out, &acc, &nacc, prefix, width)
			if next_code < 4096 {
				table[key] = next_code
				next_code += 1
				if next_code > (1 << uint(width)) && width < 12 do width += 1
			} else {
				emit(&block, out, &acc, &nacc, clear_code, width)
				clear(&table)
				next_code = eoi + 1
				width = min_code + 1
			}
			prefix = k
		}
		emit(&block, out, &acc, &nacc, prefix, width)
	}
	emit(&block, out, &acc, &nacc, eoi, width)
	if nacc > 0 do append(&block, u8(acc & 0xFF))
	if len(block) > 0 {
		append(out, u8(len(block)))
		append(out, ..block[:])
	}
	append(out, 0) // block terminator
}
