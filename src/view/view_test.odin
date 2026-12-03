// Run from the repo root: odin test src/view
// Compare compositing against the reference PNG fixtures.
package view

import "core:fmt"
import "core:image/png"
import vmem "core:mem/virtual"
import "core:os"
import "core:strings"
import "core:testing"
import "../ase"
import "../doc"

// Channel difference allowed per pixel: our blending is float W3C math,
// Aseprite's is 8-bit integer math, so the last bit can round differently.
TOLERANCE :: 2

// ponytail: tilemap.aseprite is skipped until tilemaps render.
FILES :: []string{"blend", "indexed", "rgba", "gray", "demo", "slime", "cat"}

@(test)
composite_matches_aseprite :: proc(t: ^testing.T) {
	arena: vmem.Arena
	context.allocator = vmem.arena_allocator(&arena)
	defer vmem.arena_destroy(&arena)

	for name in FILES {
		path := fmt.tprintf("testdata/%s.aseprite", name)
		if name == "cat" do path = "cat.aseprite"
		data, rerr := os.read_entire_file(path, context.allocator)
		if !testing.expectf(t, rerr == nil, "%s: %v", path, rerr) do continue
		spr, err := ase.read(data)
		if !testing.expectf(t, err == .None, "%s: %v", path, err) do continue

		for f in 0 ..< len(spr.frames) {
			exp_path := fmt.tprintf("testdata/expected/%s_%d.png", name, f)
			img, perr := png.load_from_file(exp_path, {.alpha_add_if_missing})
			if !testing.expectf(t, perr == nil, "%s: %v", exp_path, perr) do continue
			want := img.pixels[:]
			got := composite(&spr, f)
			if !testing.expectf(t, len(want) == len(got), "%s: size %d vs %d", exp_path, len(got), len(want)) do continue

			// Worst pixel per row: in blend.aseprite each row is one blend mode.
			for y in 0 ..< spr.h {
				worst, worst_x := 0, -1
				for x in 0 ..< spr.w {
					i := (y * spr.w + x) * 4
					d := pixel_diff(got[i:][:4], want[i:][:4])
					if d > worst do worst, worst_x = d, x
				}
				if worst <= TOLERANCE do continue
				i := (y * spr.w + worst_x) * 4
				mode := fmt.tprintf("(%v)", Blend(y)) if name == "blend" else ""
				testing.expectf(t, false, "%s frame %d row %d %s: off by %d at x=%d: got %v want %v",
					name, f, y, mode, worst, worst_x, got[i:][:4], want[i:][:4])
			}
		}
	}
}

// Largest channel difference; fully transparent pixels compare equal whatever their RGB.
pixel_diff :: proc(a, b: []u8) -> int {
	if a[3] == 0 && b[3] == 0 do return 0
	d := 0
	for i in 0 ..< 4 do d = max(d, abs(int(a[i]) - int(b[i])))
	return d
}

@(test)
grid_round_numbers :: proc(t: ^testing.T) {
	arena: vmem.Arena
	context.allocator = vmem.arena_allocator(&arena)
	defer vmem.arena_destroy(&arena)

	spr := doc.new_sprite(3, 2, .Indexed)
	spr.frames[0].cels = make([dynamic]doc.Cel)
	append(&spr.frames[0].cels, doc.Cel{kind = .Image, opacity = 255, image = {w = 3, h = 2, pixels = []u8{1, 0, 12, 0, 0, 1}}})
	got := grid(&spr, composite(&spr, 0))
	want := "3x2\n  012\n0 1.c\n1 ..1\n1=#000000[1] c=#00e436[12]\n"
	testing.expectf(t, got == want, "got:\n%s\nwant:\n%s", got, want)
}

@(test)
sheet_json_is_in_exported_pixels :: proc(t: ^testing.T) {
	spr := doc.new_sprite(32, 32, .Indexed)
	for _ in 0 ..< 5 do append(&spr.frames, doc.Frame{duration = 100})
	j := sheet_json(&spr, "s.png", 4)
	testing.expect(t, strings.contains(j, `"frame": { "x": 128, "y": 0, "w": 128, "h": 128 }`), j)
	testing.expect(t, strings.contains(j, `"size": { "w": 768, "h": 128 }, "scale": "4"`), j)
	testing.expect(t, strings.contains(j, `"sourceSize": { "w": 128, "h": 128 }`), j)
}
