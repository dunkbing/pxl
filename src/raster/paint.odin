package raster

import "../doc"

Paint_Error :: enum {
	None,
	No_Such_Layer,
	No_Such_Frame,
	Not_Paintable, // group or tilemap layer
	Background_Erase, // the background layer has no transparency
}

// Paint `c` (in the sprite's colour mode) on every pixel of `m`, on one layer
// in one frame. Creates the cel if missing and grows it if the mask reaches
// past it: Aseprite stores cels trimmed, the canvas coordinates stay the same.
paint :: proc(spr: ^doc.Sprite, layer, frame: int, m: Mask, c: doc.Color) -> Paint_Error {
	return put(spr, layer, frame, m, c, erase = false)
}

erase :: proc(spr: ^doc.Sprite, layer, frame: int, m: Mask) -> Paint_Error {
	return put(spr, layer, frame, m, doc.transparent(spr), erase = true)
}

@(private)
put :: proc(spr: ^doc.Sprite, layer, frame: int, m: Mask, c: doc.Color, erase: bool) -> Paint_Error {
	if layer < 0 || layer >= len(spr.layers) do return .No_Such_Layer
	if frame < 0 || frame >= len(spr.frames) do return .No_Such_Frame
	l := spr.layers[layer]
	if l.kind != .Normal do return .Not_Paintable
	if erase && doc.is_background(l) do return .Background_Erase
	bx, by, bw, bh, any := bbox(m)
	if !any do return .None

	cel := doc.get_cel(spr, layer, frame)
	if cel == nil {
		if erase do return .None
		append(&spr.frames[frame].cels, doc.Cel{layer = layer, x = bx, y = by, opacity = 255, kind = .Image})
		cel = &spr.frames[frame].cels[len(spr.frames[frame].cels) - 1]
		cel.image = new_image(spr, bw, bh)
	} else if cel.kind != .Image {
		return .Not_Paintable
	} else if !erase {
		grow(spr, cel, bx, by, bw, bh)
	}

	for y in by ..< by + bh do for x in bx ..< bx + bw {
		if !get(m, x, y) do continue
		cx, cy := x - cel.x, y - cel.y
		if cx < 0 || cy < 0 || cx >= cel.image.w || cy >= cel.image.h do continue // erase outside the cel
		doc.image_set(cel.image, spr.mode, cx, cy, c)
	}
	return .None
}

Pixel :: struct {
	x, y: int,
	c:    doc.Color,
}

// Write individual pixels (any colours) in one go, growing the cel once.
put_pixels :: proc(spr: ^doc.Sprite, layer, frame: int, px: []Pixel) -> Paint_Error {
	if layer < 0 || layer >= len(spr.layers) do return .No_Such_Layer
	if frame < 0 || frame >= len(spr.frames) do return .No_Such_Frame
	if spr.layers[layer].kind != .Normal do return .Not_Paintable
	m := make_mask(spr.w, spr.h, context.temp_allocator)
	for p in px do set(m, p.x, p.y)
	// paint the bounding area with nothing first: creates/grows the cel
	bx, by, bw, bh, any := bbox(m)
	if !any do return .None
	cel := doc.get_cel(spr, layer, frame)
	if cel == nil {
		append(&spr.frames[frame].cels, doc.Cel{layer = layer, x = bx, y = by, opacity = 255, kind = .Image})
		cel = &spr.frames[frame].cels[len(spr.frames[frame].cels) - 1]
		cel.image = new_image(spr, bw, bh)
	} else if cel.kind != .Image {
		return .Not_Paintable
	} else {
		grow(spr, cel, bx, by, bw, bh)
	}
	for p in px {
		if !get(m, p.x, p.y) do continue // off canvas
		doc.image_set(cel.image, spr.mode, p.x - cel.x, p.y - cel.y, p.c)
	}
	return .None
}

new_image :: proc(spr: ^doc.Sprite, w, h: int) -> doc.Image {
	img := doc.Image{w = w, h = h, pixels = make([]u8, w * h * doc.bytes_per_pixel(spr.mode))}
	if t := doc.transparent(spr); t != {} {
		for y in 0 ..< h do for x in 0 ..< w do doc.image_set(img, spr.mode, x, y, t)
	}
	return img
}

// Enlarge `cel` so it also covers the box (x, y, w, h), keeping its pixels in place.
grow :: proc(spr: ^doc.Sprite, cel: ^doc.Cel, x, y, w, h: int) {
	x0, y0 := min(cel.x, x), min(cel.y, y)
	x1, y1 := max(cel.x + cel.image.w, x + w), max(cel.y + cel.image.h, y + h)
	if x0 == cel.x && y0 == cel.y && x1 - x0 == cel.image.w && y1 - y0 == cel.image.h do return
	img := new_image(spr, x1 - x0, y1 - y0)
	bpp := doc.bytes_per_pixel(spr.mode)
	ox, oy := cel.x - x0, cel.y - y0
	for row in 0 ..< cel.image.h {
		src := cel.image.pixels[row * cel.image.w * bpp:][:cel.image.w * bpp]
		copy(img.pixels[((oy + row) * img.w + ox) * bpp:], src)
	}
	cel.x, cel.y, cel.image = x0, y0, img
}

// The region a bucket fill at (x, y) would cover on this layer: 4-connected
// pixels of exactly the same value.
flood_layer :: proc(spr: ^doc.Sprite, layer, frame, x, y: int) -> Mask {
	Ctx :: struct {
		spr:          ^doc.Sprite,
		layer, frame: int,
		want:         doc.Color,
	}
	ctx := Ctx{spr, layer, frame, doc.pixel_at(spr, layer, frame, x, y)}
	m := make_mask(spr.w, spr.h)
	flood(m, x, y, proc(data: rawptr, x, y: int) -> bool {
		c := (^Ctx)(data)
		return doc.pixel_at(c.spr, c.layer, c.frame, x, y) == c.want
	}, &ctx)
	return m
}
