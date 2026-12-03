// .aseprite reader. Spec: https://github.com/aseprite/aseprite/blob/main/docs/ase-file-specs.md
package ase

import "core:compress/deflate"
import "../doc"

Error :: enum {
	None,
	Bad_Magic,
	Bad_Depth,
	Bad_Frame_Magic,
	Truncated,
	Bad_Chunk,
}

// Your reader from lesson 1, plus `err`: reading past the end sets it
// and returns zeros instead of crashing, so corrupt files become an Error.
Reader :: struct {
	data: []u8,
	pos:  int,
	err:  bool,
}

take :: proc(r: ^Reader, n: int) -> []u8 {
	if n < 0 || r.pos + n > len(r.data) {
		r.err = true
		r.pos = len(r.data)
		return nil
	}
	b := r.data[r.pos:][:n]
	r.pos += n
	return b
}

read_u8 :: proc(r: ^Reader) -> u8 {
	b := take(r, 1)
	return b[0] if len(b) == 1 else 0
}

read_u16 :: proc(r: ^Reader) -> u16 {
	lo := read_u8(r)
	hi := read_u8(r)
	return u16(lo) | u16(hi) << 8
}

read_u32 :: proc(r: ^Reader) -> u32 {
	lo := read_u16(r)
	hi := read_u16(r)
	return u32(lo) | u32(hi) << 16
}

read_i16 :: proc(r: ^Reader) -> i16 {
	return i16(read_u16(r))
}

read_string :: proc(r: ^Reader) -> string {
	n := read_u16(r)
	return string(take(r, int(n)))
}

// Who the next User Data chunk (0x2020) belongs to: the chunk right before it.
UD_Target :: enum {
	None,
	Sprite,
	Layer,
	Cel,
	Tag, // after a Tags chunk: one user data per tag, in order
	Raw, // e.g. a tileset: its own user data, then one per tile
}

// ponytail: the sprite borrows `data` (names, raw chunks, raw cels); keep it alive.
read :: proc(data: []u8) -> (spr: doc.Sprite, err: Error) {
	r := Reader{data = data}
	read_u32(&r) // file size
	if read_u16(&r) != 0xA5E0 do return spr, .Bad_Magic
	nframes := int(read_u16(&r))
	spr.w = int(read_u16(&r))
	spr.h = int(read_u16(&r))
	switch depth := read_u16(&r); depth {
	case 8, 16, 32: spr.mode = doc.Color_Mode(depth)
	case: return spr, .Bad_Depth
	}
	spr.flags = read_u32(&r)
	spr.speed = read_u16(&r)
	r.pos += 8
	spr.transparent_index = read_u8(&r)
	r.pos += 3
	spr.ncolors = read_u16(&r)
	spr.pixel_w = read_u8(&r)
	spr.pixel_h = read_u8(&r)
	spr.grid_x = read_i16(&r)
	spr.grid_y = read_i16(&r)
	spr.grid_w = read_u16(&r)
	spr.grid_h = read_u16(&r)
	r.pos = 128 // header is always 128 bytes
	if r.err || r.pos > len(data) do return spr, .Truncated

	have_new_palette := false
	for fi in 0 ..< nframes {
		frame_start := r.pos
		frame_end := frame_start + int(read_u32(&r))
		if read_u16(&r) != 0xF1FA do return spr, .Bad_Frame_Magic
		old_chunks := read_u16(&r)
		fr := doc.Frame{duration = read_u16(&r)}
		r.pos += 2
		nchunks := int(read_u32(&r))
		if nchunks == 0 do nchunks = int(old_chunks)
		if r.err || frame_end < r.pos || frame_end > len(data) do return spr, .Truncated

		target, target_idx := UD_Target.None, 0
		for _ in 0 ..< nchunks {
			chunk_start := r.pos
			size := int(read_u32(&r))
			type := read_u16(&r)
			chunk_end := chunk_start + size
			if r.err || size < 6 || chunk_end > frame_end do return spr, .Truncated
			c := Reader{data = data[r.pos:chunk_end]}

			switch {
			case fi == 0 && (type == 0x0004 || type == 0x0011):
				// Old palette: what Aseprite writes when no colour needs alpha.
				// Superseded by 0x2019 if both exist.
				if !have_new_palette do read_old_palette(&c, &spr, six_bit = type == 0x0011)
				target = .Sprite
			case fi == 0 && type == 0x2019:
				read_palette(&c, &spr)
				have_new_palette = true
				target = .Sprite
			case fi == 0 && type == 0x2004:
				append(&spr.layers, read_layer(&c, spr.flags))
				target, target_idx = .Layer, len(spr.layers) - 1
			case fi == 0 && type == 0x2018:
				read_tags(&c, &spr)
				target, target_idx = .Tag, 0
			case type == 0x2005:
				cel, ok := read_cel(&c, spr.mode)
				if !ok do return spr, .Bad_Chunk
				append(&fr.cels, cel)
				target, target_idx = .Cel, len(fr.cels) - 1
			case type == 0x2006 && target == .Cel:
				fr.cels[target_idx].extra = c.data
			case type == 0x2020 && target != .None:
				switch target {
				case .None:
				case .Sprite: spr.user_data = c.data; target = .None
				case .Layer: spr.layers[target_idx].user_data = c.data; target = .None
				case .Cel: fr.cels[target_idx].user_data = c.data; target = .None
				case .Tag:
					if target_idx < len(spr.tags) do spr.tags[target_idx].user_data = c.data
					target_idx += 1
				case .Raw: append(&fr.raw[target_idx].user_data, c.data)
				}
			case:
				// Anything else (slices, tilesets, colour profile, palettes in
				// later frames, unknown chunks) is kept byte for byte.
				append(&fr.raw, doc.Raw_Chunk{type = type, data = c.data})
				target, target_idx = .Raw, len(fr.raw) - 1
			}
			if c.err do return spr, .Bad_Chunk
			r.pos = chunk_end // trust the size, not our parsing
		}
		append(&spr.frames, fr)
		r.pos = frame_end
	}
	return spr, .None
}

read_old_palette :: proc(c: ^Reader, spr: ^doc.Sprite, six_bit: bool) {
	idx := 0
	packets := read_u16(c) // not inline: a range bound is re-evaluated every iteration
	for _ in 0 ..< packets {
		idx += int(read_u8(c)) // entries to skip
		n := int(read_u8(c))
		if n == 0 do n = 256
		for _ in 0 ..< n {
			rgb := take(c, 3)
			if c.err do return
			if idx >= len(spr.palette) do resize(&spr.palette, idx + 1)
			e := &spr.palette[idx]
			e.rgba = {rgb[0], rgb[1], rgb[2], 255}
			if six_bit do for i in 0 ..< 3 do e.rgba[i] = u8(int(rgb[i]) * 255 / 63)
			idx += 1
		}
	}
}

read_palette :: proc(c: ^Reader, spr: ^doc.Sprite) {
	size := int(read_u32(c))
	first := int(read_u32(c))
	last := int(read_u32(c))
	c.pos += 8
	if size > 65536 || last >= size || first > last {
		c.err = true
		return
	}
	resize(&spr.palette, size)
	for i in first ..= last {
		e := &spr.palette[i]
		flags := read_u16(c)
		copy(e.rgba[:], take(c, 4))
		if flags & 1 != 0 {
			e.has_name = true
			e.name = read_string(c)
		}
		if c.err do return
	}
}

read_layer :: proc(c: ^Reader, sprite_flags: u32) -> (l: doc.Layer) {
	l.flags = read_u16(c)
	l.kind = doc.Layer_Kind(read_u16(c))
	l.child_level = read_u16(c)
	c.pos += 4 // default width/height, ignored by Aseprite
	l.blend = read_u16(c)
	l.opacity = read_u8(c)
	c.pos += 3
	l.name = read_string(c)
	if l.kind == .Tilemap do l.tileset = read_u32(c)
	if sprite_flags & doc.FLAG_LAYER_UUID != 0 do copy(l.uuid[:], take(c, 16))
	return
}

read_tags :: proc(c: ^Reader, spr: ^doc.Sprite) {
	n := int(read_u16(c))
	c.pos += 8
	for _ in 0 ..< n {
		t: doc.Tag
		t.from = read_u16(c)
		t.to = read_u16(c)
		t.dir = doc.Tag_Dir(read_u8(c))
		t.repeat = read_u16(c)
		c.pos += 6
		copy(t.color[:], take(c, 3))
		c.pos += 1
		t.name = read_string(c)
		if c.err do return
		append(&spr.tags, t)
	}
}

read_cel :: proc(c: ^Reader, mode: doc.Color_Mode) -> (cel: doc.Cel, ok: bool) {
	cel.layer = int(read_u16(c))
	cel.x = int(read_i16(c))
	cel.y = int(read_i16(c))
	cel.opacity = read_u8(c)
	kind := read_u16(c)
	cel.z_index = read_i16(c)
	c.pos += 5
	switch kind {
	case 0, 2: // raw, compressed
		cel.kind = .Image
		w, h := int(read_u16(c)), int(read_u16(c))
		size := w * h * doc.bytes_per_pixel(mode)
		cel.image = {w = w, h = h}
		if kind == 0 {
			cel.image.pixels = take(c, size)
		} else {
			out: [dynamic]u8
			rest := take(c, len(c.data) - c.pos)
			// max_output_size: a corrupt stream can't inflate past the image size
			if deflate.decompress_zlib(&out, rest, size, {max_output_size = size}) != nil do return
			if len(out) != size do return
			cel.image.pixels = out[:]
		}
	case 1:
		cel.kind = .Linked
		cel.link = int(read_u16(c))
	case 3: // tilemap: kept opaque
		cel.kind = .Tilemap
		cel.tilemap = take(c, len(c.data) - c.pos)
	case:
		return
	}
	return cel, !c.err
}
