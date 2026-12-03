package doc

// A pixel value in the sprite's own colour mode:
//   Indexed   {index, 0, 0, 0}
//   Grayscale {value, alpha, 0, 0}
//   RGBA      {r, g, b, a}
Color :: [4]u8

// PICO-8, used as the default palette (after a transparent entry 0).
PICO8 :: [16][4]u8 {
	{0, 0, 0, 255}, {29, 43, 83, 255}, {126, 37, 83, 255}, {0, 135, 81, 255},
	{171, 82, 54, 255}, {95, 87, 79, 255}, {194, 195, 199, 255}, {255, 241, 232, 255},
	{255, 0, 77, 255}, {255, 163, 0, 255}, {255, 236, 39, 255}, {0, 228, 54, 255},
	{41, 173, 255, 255}, {131, 118, 156, 255}, {255, 119, 168, 255}, {255, 204, 170, 255},
}

// A sprite as Aseprite's File > New makes it: one layer, one 100 ms frame.
// Palette: entry 0 is transparent (Aseprite's default transparent index),
// then the 16 PICO-8 colours at indices 1..16.
new_sprite :: proc(w, h: int, mode: Color_Mode) -> (spr: Sprite) {
	spr.w, spr.h, spr.mode = w, h, mode
	spr.flags = FLAG_LAYER_OPACITY_VALID
	spr.pixel_w, spr.pixel_h = 1, 1
	spr.grid_w, spr.grid_h = 16, 16
	append(&spr.palette, Palette_Entry{rgba = {0, 0, 0, 0}})
	for c in PICO8 do append(&spr.palette, Palette_Entry{rgba = c})
	spr.ncolors = u16(len(spr.palette))
	append(&spr.layers, Layer{name = "Layer 1", flags = LAYER_VISIBLE | LAYER_EDITABLE, opacity = 255})
	append(&spr.frames, Frame{duration = 100})
	return
}

find_layer :: proc(spr: ^Sprite, name: string) -> (int, bool) {
	for l, i in spr.layers do if l.name == name do return i, true
	return -1, false
}

// The cel holding the pixels of (layer, frame). Linked cels resolve to the
// cel they share, so editing through the result edits every linked frame.
get_cel :: proc(spr: ^Sprite, layer, frame: int) -> ^Cel {
	if frame < 0 || frame >= len(spr.frames) do return nil
	for &c in spr.frames[frame].cels {
		if c.layer != layer do continue
		if c.kind == .Linked && c.link != frame do return get_cel(spr, layer, c.link)
		return &c
	}
	return nil
}

is_background :: proc(l: Layer) -> bool {
	return l.flags & LAYER_BACKGROUND != 0
}

// What an empty pixel holds in this sprite.
transparent :: proc(spr: ^Sprite) -> Color {
	return {spr.transparent_index, 0, 0, 0} if spr.mode == .Indexed else {}
}

image_get :: proc(img: Image, mode: Color_Mode, x, y: int) -> (c: Color) {
	bpp := bytes_per_pixel(mode)
	i := (y * img.w + x) * bpp
	copy(c[:bpp], img.pixels[i:][:bpp])
	return
}

image_set :: proc(img: Image, mode: Color_Mode, x, y: int, c: Color) {
	bpp := bytes_per_pixel(mode)
	c := c
	copy(img.pixels[(y * img.w + x) * bpp:][:bpp], c[:bpp])
}

// Pixel of a layer at canvas (x, y), or `transparent` where the cel doesn't reach.
pixel_at :: proc(spr: ^Sprite, layer, frame, x, y: int) -> Color {
	cel := get_cel(spr, layer, frame)
	if cel == nil || cel.kind != .Image do return transparent(spr)
	cx, cy := x - cel.x, y - cel.y
	if cx < 0 || cy < 0 || cx >= cel.image.w || cy >= cel.image.h do return transparent(spr)
	return image_get(cel.image, spr.mode, cx, cy)
}

// Colour as RGBA for display. Indexed: the transparent index is see-through
// except on the background layer, which is always opaque.
to_rgba :: proc(spr: ^Sprite, c: Color, background := false) -> [4]u8 {
	switch spr.mode {
	case .Indexed:
		i := int(c[0])
		if (i == int(spr.transparent_index) && !background) || i >= len(spr.palette) do return {}
		p := spr.palette[i].rgba
		if background do p[3] = 255
		return p
	case .Grayscale:
		return {c[0], c[0], c[0], c[1]}
	case .RGBA:
		return c
	}
	return {}
}
