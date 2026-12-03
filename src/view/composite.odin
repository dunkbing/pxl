// Flatten a frame to RGBA, the way Aseprite shows and exports it.
package view

import "core:slice"
import "../doc"

// Returns w*h*4 RGBA bytes. `only_layer` >= 0 shows that one layer as-is
// (no opacity, blend or visibility), for looking at a single layer.
// ponytail: tilemap layers aren't drawn yet (needs tileset decoding).
composite :: proc(spr: ^doc.Sprite, frame: int, only_layer := -1) -> []u8 {
	out := make([]u8, spr.w * spr.h * 4)
	if frame < 0 || frame >= len(spr.frames) do return out

	// A layer shows only if it and every group above it are visible.
	// Groups come right before their children in the layer list.
	visible := make([]bool, len(spr.layers), context.temp_allocator)
	group_visible: [64]bool
	for l, i in spr.layers {
		lvl := min(int(l.child_level), len(group_visible) - 1)
		v := l.flags & doc.LAYER_VISIBLE != 0 && (lvl == 0 || group_visible[lvl - 1])
		visible[i] = v
		if l.kind == .Group do group_visible[lvl] = v
	}

	// Draw order is layer index + the cel's z-index; ties go by z-index.
	Item :: struct {
		layer, order, z: int,
	}
	items := make([dynamic]Item, context.temp_allocator)
	for own in spr.frames[frame].cels {
		if own.layer < 0 || own.layer >= len(spr.layers) do continue
		l := spr.layers[own.layer]
		if only_layer >= 0 {
			if own.layer != only_layer do continue
		} else if !visible[own.layer] || l.kind != .Normal || l.flags & doc.LAYER_REFERENCE != 0 {
			continue
		}
		append(&items, Item{own.layer, own.layer + int(own.z_index), int(own.z_index)})
	}
	slice.sort_by(items[:], proc(a, b: Item) -> bool {
		return a.order < b.order || (a.order == b.order && a.z < b.z)
	})

	for it in items {
		l := spr.layers[it.layer]
		cel := doc.get_cel(spr, it.layer, frame) // follows links
		if cel == nil || cel.kind != .Image do continue
		opacity, mode := 255, Blend.Normal
		if only_layer < 0 {
			layer_opacity := int(l.opacity) if spr.flags & doc.FLAG_LAYER_OPACITY_VALID != 0 else 255
			opacity = mul_un8(int(cel.opacity), layer_opacity)
			mode = Blend(l.blend) if l.blend <= u16(max(Blend)) else .Normal
		}
		bg := doc.is_background(l)
		for cy in 0 ..< cel.image.h {
			y := cel.y + cy
			if y < 0 || y >= spr.h do continue
			for cx in 0 ..< cel.image.w {
				x := cel.x + cx
				if x < 0 || x >= spr.w do continue
				src := doc.to_rgba(spr, doc.image_get(cel.image, spr.mode, cx, cy), bg)
				if src[3] == 0 do continue
				i := (y * spr.w + x) * 4
				dst := [4]u8{out[i], out[i + 1], out[i + 2], out[i + 3]}
				px := blend_px(dst, src, opacity, mode)
				copy(out[i:][:4], px[:])
			}
		}
	}
	return out
}

// Onion skin: this frame, with every pixel that differs in the previous frame tinted
// red and in the next frame tinted green, drawn on top so it shows even over an
// opaque background. Parts that don't move stay untinted; stray tints are boiling.
onion :: proc(spr: ^doc.Sprite, frame: int, layer := -1) -> []u8 {
	out := composite(spr, frame, layer)
	n := len(spr.frames)
	if n < 2 do return out
	cur := make([]u8, len(out), context.temp_allocator)
	copy(cur, out)
	ghosts := [2]struct {
		f:    int,
		tint: [4]u8,
	}{{(frame + 1) % n, {60, 220, 90, 255}}, {(frame - 1 + n) % n, {240, 60, 60, 255}}}
	for g in ghosts {
		if g.f == frame do continue
		img := composite(spr, g.f, layer)
		for i in 0 ..< spr.w * spr.h {
			p := i * 4
			if img[p + 3] == 0 || (img[p] == cur[p] && img[p + 1] == cur[p + 1] && img[p + 2] == cur[p + 2] && img[p + 3] == cur[p + 3]) do continue
			dst := [4]u8{out[p], out[p + 1], out[p + 2], out[p + 3]}
			px := blend_px(dst, g.tint, 110, .Normal)
			copy(out[p:][:4], px[:])
		}
	}
	return out
}
