// odin test src/lang
package lang

import "core:fmt"
import "core:strings"
import "core:testing"
import vmem "core:mem/virtual"
import "../doc"
import "../view"

new_state :: proc(spr: ^doc.Sprite) -> State {
	return State{spr = spr}
}

bare :: proc(spr: ^doc.Sprite, frame := 0) -> string {
	return view.grid(spr, view.composite(spr, frame), bare = true)
}

@(test)
look_output_is_valid_input :: proc(t: ^testing.T) {
	arena: vmem.Arena
	context.allocator = vmem.arena_allocator(&arena)
	defer vmem.arena_destroy(&arena)

	rows := "..kk..\n.kgGk.\nkgwggk\n.kkkk.\n"
	src := fmt.tprintf("sprite 6 4\ncolor k #1b1630\ncolor g #8ccf63\ncolor G #4c8a44\ncolor w #fff6e0\ngrid 0 0\n%send\n", rows)
	spr: doc.Sprite
	st := new_state(&spr)
	err := run(&st, src)
	testing.expectf(t, err == nil, "%v", err)
	got := bare(&spr)
	testing.expectf(t, got == rows, "look --bare:\n%s\nwant:\n%s", got, rows)

	// paste it back onto a fresh sprite: same pixels
	spr2: doc.Sprite
	st2 := new_state(&spr2)
	err = run(&st2, fmt.tprintf("sprite 6 4\ncolor k #1b1630\ncolor g #8ccf63\ncolor G #4c8a44\ncolor w #fff6e0\ngrid 0 0\n%send\n", got))
	testing.expectf(t, err == nil, "%v", err)
	testing.expect_value(t, bare(&spr2), rows)
}

@(test)
shapes_regions_and_frames :: proc(t: ^testing.T) {
	arena: vmem.Arena
	context.allocator = vmem.arena_allocator(&arena)
	defer vmem.arena_destroy(&arena)

	spr: doc.Sprite
	st := new_state(&spr)
	err := run(&st, `
sprite 7 7 pico8
ball = circle(3, 3, 2)          // keys 1..f are the PICO-8 colours
fill ball c
fill outline(ball) 1
fill rim(ball, top_left) & ball b
fill side(ball, bottom_right) - rim(ball, top_left) 3
frame 1 from 0 dur=50
erase rect(0, 0, 7, 3)
tag bounce 0 1 pingpong
`)
	testing.expectf(t, err == nil, "%v", err)
	want := "..111..\n.1bbb1.\n1bcccb1\n1bc3331\n1bc3331\n.1b331.\n..111..\n"
	got := bare(&spr, 0)
	testing.expectf(t, got == want, "frame 0:\n%s\nwant:\n%s", got, want)
	testing.expect_value(t, bare(&spr, 1), ".......\n.......\n.......\n1bc3331\n1bc3331\n.1b331.\n..111..\n")
	testing.expect_value(t, spr.frames[1].duration, 50)
	testing.expect_value(t, spr.tags[0].dir, doc.Tag_Dir.Ping_Pong)
	testing.expect_value(t, len(st.report.regions), 1)
}

@(test)
errors_point_at_the_problem :: proc(t: ^testing.T) {
	arena: vmem.Arena
	context.allocator = vmem.arena_allocator(&arena)
	defer vmem.arena_destroy(&arena)

	Case :: struct {
		src:       string,
		line, col: int,
		has:       string,
	}
	cases := []Case {
		{"fill all() 1", 1, 1, "start the script with `sprite"},
		{"sprite 4 4\nhead = circle(1,1,1)\nfill haed 1", 3, 6, "did you mean 'head'"},
		{"sprite 4 4\nfill all() z", 2, 12, "not a palette key"},
		{"sprite 4 4\nfill all() #123456", 2, 12, "not in the palette"},
		{"sprite 4 4\nfil all() 1", 2, 1, "did you mean 'fill'"},
		{"sprite 4 4\nfill elipse(0,0,2,2) 1", 2, 6, "did you mean 'ellipse'"},
		{"sprite 4 4\nfill rect(0,0,2) 1", 2, 6, "rect needs 4 numbers"},
		{"sprite 4 4\nfill circle 1", 2, 6, "circle is a shape"},
		{"sprite 4 4\nframe 3", 2, 7, "next new one is 1"},
		{"sprite 4 4\nlayer fx blend=multipy", 2, 16, "did you mean 'multiply'"},
		{"sprite 4 4\nlet x = 2", 2, 5, "use 2+ characters"},
		{"sprite 4 4\ndef leg hx\nfill rect(hx,0,1,1) 1", 2, 1, "def has no closing `end`"},
		{"sprite 4 4 pico8\ndef dot xx\n  fill rect(xx,0,1,1) z\nend\ndot 1", 3, 23, "(in dot, called on line 5)"},
		{"sprite 4 4 pico8\ndef dot xx\n  fill rect(xx,0,1,1) 1\nend\ndot", 5, 4, "dot needs 1 arguments (xx), got 0"},
		{"sprite 4 4\ndef loop\n  loop\nend\nloop", 3, 3, "nest more than 32 deep"},
		{"sprite 4 4 pico8\nfor fr in 0..2\n  fill rect(fr,0,1,1) z\nend", 3, 23, "(when fr = 0)"},
		{"sprite 4 4\nfill rect(nope,0,1,1) 1", 2, 11, "argument 1 must be a number"},
		{"sprite 4 4\nmove (1/0) 0", 2, 8, "division by zero"},
		{"sprite 4 4\nfor xx in 0..2000000000\nend", 2, 1, "at most 4096 values"},
		{"sprite 4 4 pico8\ngrid 0 0\n  1z\nend", 3, 4, "'z' is not a palette key"},
		{"sprite 4 4\ngrid 0 0\n  11", 2, 1, "no closing `end`"},
		{"sprite 4 4\nsprite 4 4", 2, 1, "already open"},
		{"sprite 4 4\nfill side(all(), up) 1", 2, 18, "direction must be"},
	}
	for c in cases {
		spr: doc.Sprite
		st := new_state(&spr)
		err, failed := run(&st, c.src).?
		if !testing.expectf(t, failed, "%q: expected an error", c.src) do continue
		ok := err.line == c.line && err.col == c.col && strings.contains(err.msg, c.has)
		testing.expectf(t, ok, "%q:\n  got  %d:%d %s\n  want %d:%d ...%s...", c.src, err.line, err.col, err.msg, c.line, c.col, c.has)
	}
}

@(test)
ramps_dither_flip_copy :: proc(t: ^testing.T) {
	arena: vmem.Arena
	context.allocator = vmem.arena_allocator(&arena)
	defer vmem.arena_destroy(&arena)

	spr: doc.Sprite
	st := new_state(&spr)
	err := run(&st, `
sprite 6 4 pico8
ramp xyz #c0503a
grid 0 0
  xy....
  zz....
end
flip rect(0, 0, 2, 2) h
copy rect(0, 0, 2, 2) 4 2
fill bayer(rect(2, 0, 2, 2), 8) 1
`)
	testing.expectf(t, err == nil, "%v", err)
	testing.expect_value(t, bare(&spr), "yx1...\nzz.1..\n....yx\n....zz\n")

	// a 3-key ramp is gentle: the base sits in the middle, the ends stay away from black and white
	keys := doc.palette_keys(&spr)
	lo, mid, hi := spr.palette[keys.index_of['x']].rgba, spr.palette[keys.index_of['y']].rgba, spr.palette[keys.index_of['z']].rgba
	testing.expect_value(t, mid, [4]u8{0xc0, 0x50, 0x3a, 255})
	testing.expect(t, int(lo[0]) + int(lo[1]) + int(lo[2]) > 100, "dark end isn't near-black")
	testing.expect(t, int(hi[0]) + int(hi[1]) + int(hi[2]) < 700, "light end isn't near-white")
}

@(test)
report_counts_and_warnings :: proc(t: ^testing.T) {
	arena: vmem.Arena
	context.allocator = vmem.arena_allocator(&arena)
	defer vmem.arena_destroy(&arena)

	spr: doc.Sprite
	st := new_state(&spr)
	err := run(&st, `
sprite 8 8 pico8
layer b
fill rect(0, 0, 2, 2) 1
layer a
fill rect(0, 0, 3, 1) 1
erase rect(0, 0, 1, 1)
fill rect(20, 20, 4, 4) 1
copy rect(6, 6, 2, 2) 1 1
`)
	testing.expectf(t, err == nil, "%v", err)
	// layers in index order (b before a), erases apart from paints
	testing.expect_value(t, summary(&spr, &st.report), "OK 8 statements; b f0: 4 px; a f0: 3 px, 1 px erased")
	testing.expect_value(t, len(st.report.warnings), 2)
	if len(st.report.warnings) == 2 {
		testing.expect(t, strings.contains(st.report.warnings[0], "line 8: fill region is empty"))
		testing.expect(t, strings.contains(st.report.warnings[1], "line 9: copy found no opaque pixels"))
	}

	// negative sizes are errors that name the argument; nothing else runs
	for src in ([]string{"sprite 4 4\nfill circle(1, 1, -2) 1\n", "sprite 4 4\nfill rect(0, 0, -1, 2) 1\n"}) {
		s2: doc.Sprite
		st2 := new_state(&s2)
		e, failed := run(&st2, src).?
		testing.expectf(t, failed && strings.contains(e.msg, "negative"), "%q: %v", src, e)
	}
}

@(test)
subagent_feedback_fixes :: proc(t: ^testing.T) {
	arena: vmem.Arena
	context.allocator = vmem.arena_allocator(&arena)
	defer vmem.arena_destroy(&arena)

	// a fresh sprite: empty palette, and the first layer statement names the default layer
	spr: doc.Sprite
	st := new_state(&spr)
	err := run(&st, `
sprite 6 4
color k #1a1020
color a #c04040
layer body
grid 0 0 name=dot
  kk
end
erase rect(0, 0, 6, 4)
fill dot a
color a #40c040
`)
	testing.expectf(t, err == nil, "%v", err)
	testing.expect_value(t, len(spr.palette), 4) // transparent + k + both a colours
	testing.expect_value(t, len(spr.layers), 1)
	testing.expect_value(t, spr.layers[0].name, "body")
	// the erase counts the 2 pixels that were there, not the 24 in the region
	testing.expect_value(t, summary(&spr, &st.report), "OK 8 statements; body f0: 4 px, 2 px erased")
	testing.expect_value(t, len(st.report.warnings), 1)
	if len(st.report.warnings) == 1 do testing.expect(t, strings.contains(st.report.warnings[0], "key 'a' was #c04040"))

	// canvas with an anchor moves the art and the named regions together
	err = run(&st, "canvas 8 8 bottom\nfill dot k\n")
	testing.expectf(t, err == nil, "%v", err)
	testing.expect_value(t, spr.w, 8)
	testing.expect_value(t, bare(&spr), "........\n........\n........\n........\n.kk.....\n........\n........\n........\n")
	err = run(&st, "offset 0 -1\n")
	testing.expect_value(t, bare(&spr)[9 * 3:][:9], ".kk.....\n")

	// a crop is a paste-ready grid block
	block, ok := view.crop_block(&spr, view.composite(&spr, 0), 0, 3, 4, 1)
	testing.expect(t, ok)
	testing.expect_value(t, block, "grid 0 3\n  .kk.\nend\n")

	// trimming shrinks a cel back to its pixels
	cel := doc.get_cel(&spr, 0, 0)
	doc.trim_cels(&spr)
	cel = doc.get_cel(&spr, 0, 0)
	testing.expect_value(t, cel.image.w, 2)
	testing.expect_value(t, cel.image.h, 1)
}

@(test)
reuse_remap_pad_thin :: proc(t: ^testing.T) {
	arena: vmem.Arena
	context.allocator = vmem.arena_allocator(&arena)
	defer vmem.arena_destroy(&arena)

	run_ok :: proc(t: ^testing.T, spr: ^doc.Sprite, src: string, loc := #caller_location) -> bool {
		st := new_state(spr)
		err := run(&st, src)
		return testing.expectf(t, err == nil, "%v", err, loc = loc)
	}

	// def with a grid inside is a stamp; let and arithmetic place it; args can be keys
	spr: doc.Sprite
	src := `sprite 8 4 pico8
let base = 3
def foot xx yy col
  grid xx yy
    col
    colcol
  end
end
def dot xx col
  fill rect(xx+1, base-3, 1, 1) col
end
foot 0 2 8
foot (base*2) 2 9
dot 1 c`
	// grid rows are not substituted: 'col' rows stay literal, so use real keys instead
	src, _ = strings.replace_all(src, "    col\n    colcol", "    8\n    88")
	if run_ok(t, &spr, src) {
		testing.expect_value(t, bare(&spr), "..c.....\n........\n8.....8.\n88....88\n")
	}

	// for makes frames; numbers in shape arguments take arithmetic
	spr = {}
	if run_ok(t, &spr, "sprite 6 1 pico8\nfor fr in 1..3\n  frame fr from (fr-1)\n  fill rect(fr*2-2, 0, 1, 1) 8\nend") {
		testing.expect_value(t, len(spr.frames), 4)
		testing.expect_value(t, bare(&spr, 3), "8.8.8.\n")
	}

	// copy remap=: stamp frame 0's near leg as the far leg, with darker keys, shifted left
	spr = {}
	if run_ok(t, &spr, "sprite 6 2 pico8\ngrid 3 0\n  7\n  77c\nend\ncopy all() -2 0 remap=7:5,c:3") {
		testing.expect_value(t, bare(&spr), ".5.7..\n.5537c\n")
	}

	// grid pads short rows (mirror keeps its axis) and `clear` wipes the cel first
	spr = {}
	if run_ok(t, &spr, "sprite 6 3 pico8\nfill all() 1\ngrid 0 0 clear mirror\n  8\n  .88\n  8\nend") {
		testing.expect_value(t, bare(&spr), "8....8\n.8888.\n8....8\n")
	}

	// outline(R, thin): the inner corner of a bend loses its L-shaped double at (4,5)
	spr = {}
	if run_ok(t, &spr, "sprite 9 8 pico8\nfill outline(line(1,3,5,4,6,9), thin) 1\nerase rect(0,0,9,2)") {
		testing.expect_value(t, bare(&spr), ".........\n.........\n.11......\n1..111...\n.11...1..\n...1..1..\n....1.1..\n.....1.1.\n")
	}

	// thin drops the corner of an L, keeps filled corners
	spr = {}
	if run_ok(t, &spr, "sprite 5 4 pico8\nfill line(0,0,3,0,3,3,thin) 8\nfill rect(0,2,2,2) 9\nfill thin(color(9)) 9") {
		testing.expect_value(t, bare(&spr), "888..\n...8.\n99.8.\n99.8.\n")
	}
}

@(test)
palette_remap_transforms_text :: proc(t: ^testing.T) {
	arena: vmem.Arena
	context.allocator = vmem.arena_allocator(&arena)
	defer vmem.arena_destroy(&arena)

	spr: doc.Sprite
	st := new_state(&spr)
	err := run(&st, `
sprite 8 6
palette gameboy
grid 0 0
  12..
  3...
end
rotate rect(0, 0, 2, 2) 90
fill text(4, 0, "I") 4
remap 4:2
scale rect(0, 4, 1, 1) 2
`)
	testing.expectf(t, err == nil, "%v", err)
	// gameboy binds keys 1..4; rotate turns "12/3." into "31/.2"; the I is drawn in 4 then remapped to 2
	testing.expect_value(t, bare(&spr), "31..222.\n.2...2..\n.....2..\n.....2..\n....222.\n........\n")
	testing.expect_value(t, len(spr.palette), 5)

	for src in ([]string{"sprite 4 4\npalette sweetie17\n", "sprite 4 4\nrotate all() 45\n", "sprite 4 4\nfill text(0,0,\"é\") 1\n"}) {
		s2: doc.Sprite
		st2 := new_state(&s2)
		_, failed := run(&st2, src).?
		testing.expectf(t, failed, "%q should fail", src)
	}
}
