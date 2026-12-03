package ase

import "../doc"

Writer :: struct {
	buf: [dynamic]u8,
}

write_u8 :: proc(w: ^Writer, v: u8) {
	append(&w.buf, v)
}

write_u16 :: proc(w: ^Writer, v: u16) {
	append(&w.buf, u8(v), u8(v >> 8))
}

write_u32 :: proc(w: ^Writer, v: u32) {
	append(&w.buf, u8(v), u8(v >> 8), u8(v >> 16), u8(v >> 24))
}

write_i16 :: proc(w: ^Writer, v: i16) {
	write_u16(w, u16(v))
}

write_bytes :: proc(w: ^Writer, b: []u8) {
	append(&w.buf, ..b)
}

write_zeros :: proc(w: ^Writer, n: int) {
	resize(&w.buf, len(w.buf) + n)
}

write_string :: proc(w: ^Writer, s: string) {
	write_u16(w, u16(len(s)))
	write_bytes(w, transmute([]u8)s)
}

// Overwrite a u32 written earlier (sizes are only known after the content).
patch_u32 :: proc(w: ^Writer, at: int, v: u32) {
	w.buf[at], w.buf[at + 1], w.buf[at + 2], w.buf[at + 3] = u8(v), u8(v >> 8), u8(v >> 16), u8(v >> 24)
}

begin_chunk :: proc(w: ^Writer, type: u16) -> int {
	start := len(w.buf)
	write_u32(w, 0) // size, patched by end_chunk
	write_u16(w, type)
	return start
}

end_chunk :: proc(w: ^Writer, start: int, count: ^int) {
	patch_u32(w, start, u32(len(w.buf) - start))
	count^ += 1
}

chunk :: proc(w: ^Writer, type: u16, body: []u8, count: ^int) {
	start := begin_chunk(w, type)
	write_bytes(w, body)
	end_chunk(w, start, count)
}

EMPTY_USER_DATA :: []u8{0, 0, 0, 0} // flags = 0: no text, no colour, no properties

// Chunk order follows what Aseprite itself writes (frame 0):
// colour profile/external files, palette, sprite user data, tags,
// tilesets, layers, slices and other chunks, cels.
// Cels are always written uncompressed (valid; Aseprite compresses on its next save).
write :: proc(spr: ^doc.Sprite) -> []u8 {
	w: Writer
	write_u32(&w, 0) // file size, patched at the end
	write_u16(&w, 0xA5E0)
	write_u16(&w, u16(len(spr.frames)))
	write_u16(&w, u16(spr.w))
	write_u16(&w, u16(spr.h))
	write_u16(&w, u16(spr.mode))
	write_u32(&w, spr.flags)
	write_u16(&w, spr.speed)
	write_zeros(&w, 8)
	write_u8(&w, spr.transparent_index)
	write_zeros(&w, 3)
	write_u16(&w, spr.ncolors)
	write_u8(&w, spr.pixel_w)
	write_u8(&w, spr.pixel_h)
	write_i16(&w, spr.grid_x)
	write_i16(&w, spr.grid_y)
	write_u16(&w, spr.grid_w)
	write_u16(&w, spr.grid_h)
	write_zeros(&w, 128 - len(w.buf))

	for &fr, fi in spr.frames {
		frame_start := len(w.buf)
		write_u32(&w, 0) // frame size, patched below
		write_u16(&w, 0xF1FA)
		write_u16(&w, 0) // old chunk count, patched below
		write_u16(&w, fr.duration)
		write_zeros(&w, 2)
		write_u32(&w, 0) // chunk count, patched below
		n := 0

		if fi == 0 {
			write_raw(&w, fr.raw[:], &n, proc(t: u16) -> bool {return t == 0x2007 || t == 0x2008})
			if len(spr.palette) > 0 {
				write_palette(&w, spr, &n)
				if spr.user_data != nil do chunk(&w, 0x2020, spr.user_data, &n)
			}
			write_tags(&w, spr, &n)
			write_raw(&w, fr.raw[:], &n, proc(t: u16) -> bool {return t == 0x2023})
			for &l in spr.layers do write_layer(&w, &l, spr.flags, &n)
			write_raw(&w, fr.raw[:], &n, proc(t: u16) -> bool {return t != 0x2007 && t != 0x2008 && t != 0x2023})
		} else {
			write_raw(&w, fr.raw[:], &n, proc(t: u16) -> bool {return true})
		}
		for &cel in fr.cels do write_cel(&w, &cel, &n)

		patch_u32(&w, frame_start, u32(len(w.buf) - frame_start))
		old := u16(min(n, 0xFFFF))
		w.buf[frame_start + 6], w.buf[frame_start + 7] = u8(old), u8(old >> 8)
		patch_u32(&w, frame_start + 12, u32(n))
	}
	patch_u32(&w, 0, u32(len(w.buf)))
	return w.buf[:]
}

write_raw :: proc(w: ^Writer, raw: []doc.Raw_Chunk, n: ^int, want: proc(t: u16) -> bool) {
	for rc in raw {
		if !want(rc.type) do continue
		chunk(w, rc.type, rc.data, n)
		for ud in rc.user_data do chunk(w, 0x2020, ud, n)
	}
}

write_palette :: proc(w: ^Writer, spr: ^doc.Sprite, n: ^int) {
	start := begin_chunk(w, 0x2019)
	write_u32(w, u32(len(spr.palette)))
	write_u32(w, 0)
	write_u32(w, u32(len(spr.palette) - 1))
	write_zeros(w, 8)
	for e in spr.palette {
		write_u16(w, 1 if e.has_name else 0)
		write_bytes(w, []u8{e.rgba[0], e.rgba[1], e.rgba[2], e.rgba[3]})
		if e.has_name do write_string(w, e.name)
	}
	end_chunk(w, start, n)
}

write_tags :: proc(w: ^Writer, spr: ^doc.Sprite, n: ^int) {
	if len(spr.tags) == 0 do return
	start := begin_chunk(w, 0x2018)
	write_u16(w, u16(len(spr.tags)))
	write_zeros(w, 8)
	for t in spr.tags {
		write_u16(w, t.from)
		write_u16(w, t.to)
		write_u8(w, u8(t.dir))
		write_u16(w, t.repeat)
		write_zeros(w, 6)
		write_bytes(w, []u8{t.color[0], t.color[1], t.color[2]})
		write_u8(w, 0)
		write_string(w, t.name)
	}
	end_chunk(w, start, n)

	// User data is matched to tags by position, so if any tag has some,
	// every tag gets one (empty where missing) to keep them aligned.
	any_ud := false
	for t in spr.tags do any_ud ||= t.user_data != nil
	if !any_ud do return
	for t in spr.tags do chunk(w, 0x2020, t.user_data if t.user_data != nil else EMPTY_USER_DATA, n)
}

write_layer :: proc(w: ^Writer, l: ^doc.Layer, sprite_flags: u32, n: ^int) {
	start := begin_chunk(w, 0x2004)
	write_u16(w, l.flags)
	write_u16(w, u16(l.kind))
	write_u16(w, l.child_level)
	write_zeros(w, 4)
	write_u16(w, l.blend)
	write_u8(w, l.opacity)
	write_zeros(w, 3)
	write_string(w, l.name)
	if l.kind == .Tilemap do write_u32(w, l.tileset)
	if sprite_flags & doc.FLAG_LAYER_UUID != 0 do write_bytes(w, l.uuid[:])
	end_chunk(w, start, n)
	if l.user_data != nil do chunk(w, 0x2020, l.user_data, n)
}

write_cel :: proc(w: ^Writer, cel: ^doc.Cel, n: ^int) {
	start := begin_chunk(w, 0x2005)
	write_u16(w, u16(cel.layer))
	write_i16(w, i16(cel.x))
	write_i16(w, i16(cel.y))
	write_u8(w, cel.opacity)
	switch cel.kind {
	case .Image: write_u16(w, 0)
	case .Linked: write_u16(w, 1)
	case .Tilemap: write_u16(w, 3)
	}
	write_i16(w, cel.z_index)
	write_zeros(w, 5)
	switch cel.kind {
	case .Image:
		write_u16(w, u16(cel.image.w))
		write_u16(w, u16(cel.image.h))
		write_bytes(w, cel.image.pixels)
	case .Linked:
		write_u16(w, u16(cel.link))
	case .Tilemap:
		write_bytes(w, cel.tilemap)
	}
	end_chunk(w, start, n)
	if cel.extra != nil do chunk(w, 0x2006, cel.extra, n)
	if cel.user_data != nil do chunk(w, 0x2020, cel.user_data, n)
}
