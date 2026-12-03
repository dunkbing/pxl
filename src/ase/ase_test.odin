// Run from the repo root: odin test src/ase
package ase

import "core:os"
import "core:slice"
import "core:testing"
import vmem "core:mem/virtual"
import "../doc"

CORPUS :: []string {
	"testdata/indexed.aseprite",
	"testdata/rgba.aseprite",
	"testdata/gray.aseprite",
	"testdata/tilemap.aseprite",
	"testdata/blend.aseprite",
	"testdata/demo.aseprite",
	"testdata/slime.aseprite",
	"cat.aseprite",
}

load_file :: proc(t: ^testing.T, path: string) -> []u8 {
	data, err := os.read_entire_file(path, context.allocator)
	testing.expectf(t, err == nil, "%s: %v", path, err)
	return data
}

// write(read(write(read(f)))) == write(read(f)): nothing pxl writes gets lost
// or changed when read back.
@(test)
roundtrip_is_stable :: proc(t: ^testing.T) {
	arena: vmem.Arena
	context.allocator = vmem.arena_allocator(&arena)
	defer vmem.arena_destroy(&arena)
	for path in CORPUS {
		a, e1 := read(load_file(t, path))
		testing.expectf(t, e1 == .None, "%s: %v", path, e1)
		pass1 := write(&a)
		b, e2 := read(pass1)
		testing.expectf(t, e2 == .None, "%s pass 2: %v", path, e2)
		pass2 := write(&b)
		testing.expectf(t, slice.equal(pass1, pass2), "%s: second write differs", path)
	}
}

// Every truncated file must come back as an error, never a crash.
@(test)
truncated_files_fail_cleanly :: proc(t: ^testing.T) {
	arena: vmem.Arena
	context.allocator = vmem.arena_allocator(&arena)
	defer vmem.arena_destroy(&arena)
	for path in CORPUS {
		data := load_file(t, path)
		for n in 0 ..< len(data) {
			_, err := read(data[:n])
			if err == .None {
				testing.expectf(t, false, "%s cut at %d: read succeeded", path, n)
				break
			}
		}
	}
}

@(test)
reads_what_aseprite_wrote :: proc(t: ^testing.T) {
	arena: vmem.Arena
	context.allocator = vmem.arena_allocator(&arena)
	defer vmem.arena_destroy(&arena)
	spr, err := read(load_file(t, "testdata/indexed.aseprite"))
	testing.expect_value(t, err, Error.None)
	testing.expect_value(t, spr.mode, doc.Color_Mode.Indexed)
	testing.expect_value(t, len(spr.layers), 4)
	testing.expect_value(t, len(spr.frames), 3)
	testing.expect_value(t, spr.frames[0].duration, 150)
	testing.expect_value(t, spr.frames[2].duration, 250)
	testing.expect(t, spr.user_data != nil, "sprite user data")
	testing.expect(t, spr.layers[0].user_data != nil, "layer user data")
	testing.expect(t, spr.frames[0].cels[0].user_data != nil, "cel user data")

	shade := spr.layers[2]
	testing.expect_value(t, shade.name, "shade")
	testing.expect_value(t, shade.child_level, 1)
	testing.expect_value(t, shade.blend, 1) // multiply
	testing.expect_value(t, shade.opacity, 128)
	testing.expect_value(t, spr.layers[3].flags & doc.LAYER_VISIBLE, 0)

	testing.expect_value(t, len(spr.tags), 2)
	testing.expect_value(t, spr.tags[0].name, "idle")
	testing.expect_value(t, spr.tags[0].dir, doc.Tag_Dir.Ping_Pong)
	testing.expect_value(t, spr.tags[0].repeat, 2)

	shade_cel := spr.frames[0].cels[1]
	testing.expect_value(t, shade_cel.opacity, 200)
	testing.expect_value(t, shade_cel.z_index, 1)
	testing.expect_value(t, shade_cel.image.pixels[1 * 8 + 1], 5) // dots() put index 5 at (1,1)

	rgba, _ := read(load_file(t, "testdata/rgba.aseprite"))
	linked := rgba.frames[1].cels[1]
	testing.expect_value(t, linked.kind, doc.Cel_Kind.Linked)
	testing.expect_value(t, linked.link, 0)
}
