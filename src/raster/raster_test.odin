// odin test src/raster
package raster

import "core:strings"
import "core:testing"
import vmem "core:mem/virtual"
import "../doc"

// Mask as text, '#' = set, rows separated by '\n'.
show :: proc(m: Mask) -> string {
	b := strings.builder_make(context.temp_allocator)
	for y in 0 ..< m.h {
		for x in 0 ..< m.w do strings.write_byte(&b, '#' if get(m, x, y) else '.')
		strings.write_byte(&b, '\n')
	}
	return strings.to_string(b)
}

expect_shape :: proc(t: ^testing.T, m: Mask, want: string, loc := #caller_location) {
	got := show(m)
	testing.expectf(t, got == want, "got:\n%swant:\n%s", got, want, loc = loc)
}


@(test)
shapes :: proc(t: ^testing.T) {
	m := make_mask(7, 7)
	defer delete(m.bits)
	circle(m, 3, 3, 3)
	expect_shape(t, m, "..###..\n.#####.\n#######\n#######\n#######\n.#####.\n..###..\n")

	clear_mask(m)
	circle(m, 3, 3, 3, filled = false)
	expect_shape(t, m, "..###..\n.#...#.\n#.....#\n#.....#\n#.....#\n.#...#.\n..###..\n")

	clear_mask(m)
	ellipse(m, 0, 1, 6, 4) // even width and height
	expect_shape(t, m, ".......\n.####..\n######.\n######.\n.####..\n.......\n.......\n")

	clear_mask(m)
	line(m, 0, 0, 6, 2)
	expect_shape(t, m, "##.....\n..###..\n.....##\n.......\n.......\n.......\n.......\n")

	clear_mask(m)
	polygon(m, {{0, 6}, {6, 6}, {3, 0}})
	expect_shape(t, m, "...#...\n..###..\n..###..\n.#####.\n.#####.\n#######\n#######\n")

	clear_mask(m)
	rect(m, 1, 1, 5, 4, filled = false)
	expect_shape(t, m, ".......\n.#####.\n.#...#.\n.#...#.\n.#####.\n.......\n.......\n")
}

@(test)
set_ops_and_rings :: proc(t: ^testing.T) {
	m := make_mask(5, 5)
	defer delete(m.bits)
	rect(m, 1, 1, 3, 3)
	o := outline(m)
	defer delete(o.bits)
	expect_shape(t, o, ".###.\n#...#\n#...#\n#...#\n.###.\n")
	e := edge(m)
	defer delete(e.bits)
	expect_shape(t, e, ".....\n.###.\n.#.#.\n.###.\n.....\n")

	half := make_mask(5, 5)
	defer delete(half.bits)
	rect(half, 0, 0, 2, 5)
	subtract(m, half)
	expect_shape(t, m, ".....\n..##.\n..##.\n..##.\n.....\n")
}

clear_mask :: proc(m: Mask) {
	for &v in m.bits do v = false
}

@(test)
paint_grows_cels_and_respects_background :: proc(t: ^testing.T) {
	arena: vmem.Arena
	context.allocator = vmem.arena_allocator(&arena)
	defer vmem.arena_destroy(&arena)

	spr := doc.new_sprite(16, 16, .Indexed)
	a := make_mask(16, 16)
	rect(a, 2, 2, 2, 2)
	testing.expect_value(t, paint(&spr, 0, 0, a, {5, 0, 0, 0}), Paint_Error.None)
	cel := doc.get_cel(&spr, 0, 0)
	testing.expect_value(t, cel.x, 2)
	testing.expect_value(t, cel.image.w, 2)

	// painting far away grows the same cel; earlier pixels stay put
	b := make_mask(16, 16)
	set(b, 10, 12)
	paint(&spr, 0, 0, b, {7, 0, 0, 0})
	cel = doc.get_cel(&spr, 0, 0)
	testing.expect_value(t, len(spr.frames[0].cels), 1)
	testing.expect_value(t, cel.x, 2)
	testing.expect_value(t, cel.y, 2)
	testing.expect_value(t, cel.image.w, 9)
	testing.expect_value(t, cel.image.h, 11)
	testing.expect_value(t, doc.pixel_at(&spr, 0, 0, 3, 3)[0], 5)
	testing.expect_value(t, doc.pixel_at(&spr, 0, 0, 10, 12)[0], 7)
	testing.expect_value(t, doc.pixel_at(&spr, 0, 0, 6, 6)[0], spr.transparent_index)

	// flood fills the same-colour region only
	f := flood_layer(&spr, 0, 0, 2, 2)
	n := 0
	for v in f.bits do n += int(v)
	testing.expect_value(t, n, 4)

	spr.layers[0].flags |= doc.LAYER_BACKGROUND
	testing.expect_value(t, erase(&spr, 0, 0, a), Paint_Error.Background_Erase)
	testing.expect_value(t, paint(&spr, 5, 0, a, {1, 0, 0, 0}), Paint_Error.No_Such_Layer)
}
