package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "ase"
import "doc"
import "lang"
import "lint"
import "mcp"
import "raster"
import "skill"
import "view"

// Odin's core library changes between monthly releases; fail with the reason instead of API errors.
REQUIRED_ODIN :: "dev-2026-12"
#assert(ODIN_VERSION == REQUIRED_ODIN, "pxl builds with Odin dev-2026-12 only (see README); run `odin version` to see yours")

USAGE :: `usage:
  pxl mcp [folder]                  MCP server on stdio (tools: eval, look, tx, export);
                                    files must stay inside folder (default: the current one)
  pxl spec                          the drawing language reference
  pxl skill [topic]                 the pixel-art skill (how to draw well with pxl)
  pxl eval <file.aseprite> [script|-] [--new] [--quiet] [--look [look options]]
                                    run a pxl script (stdin if no script) and save;
                                    nothing is written if any line fails;
                                    the previous file is kept as <file>.bak
                                    (--new: start over from a script that begins with
                                    sprite, no .bak; --quiet: one short OK line)
  pxl info <file.aseprite> [--bounds]
  pxl lint <file.aseprite>          lone pixels, colour budget, near-duplicates, shimmer, baseline
                                    layers, frames, tags, palette keys
                                    (--bounds: each frame's opaque box)
  pxl look <file.aseprite> [--frame N] [--layer NAME] [--bare] [--crop x,y,w,h]
                                    (--crop: a paste-ready grid X Y ... end block)
                                    text grid with rulers + legend (--bare: rows only)
  pxl png  <file.aseprite> <out.png> [--frame N] [--layer NAME] [--scale N] [--strip|--onion] [--bg RRGGBB]
                                    (--strip: all frames in a row; --onion: prev/next frames tinted underneath;
                                    --bg: preview on a background colour)
  pxl export <file.aseprite> <out.png|out.gif> [--scale N]
                                    .gif: animation; .png: image, or sheet + .json atlas if animated
  pxl copy <in.aseprite> <out.aseprite>                  read + write (round trip)
  pxl demo <out.aseprite>                                draw a test sprite from scratch
`

main :: proc() {
	args := os.args
	if (len(args) == 2 || len(args) == 3) && args[1] == "mcp" {
		// the workspace is the current folder, or the one given (for clients that can't set it)
		if len(args) == 3 {
			if err := os.change_directory(args[2]); err != nil do fail("%s: %v", args[2], err)
		}
		mcp.serve()
		return
	}
	if (len(args) == 2 || len(args) == 3) && args[1] == "skill" {
		// the pixel-art skill, embedded: for agents that don't load Claude Code plugins
		name := args[2] if len(args) == 3 else "SKILL"
		d, ok := skill.find(name)
		if !ok do fail("no skill topic '%s': run `pxl skill` for the list", name)
		fmt.print(d.text)
		if len(args) == 2 {
			fmt.println("\n## Topics (pxl skill <topic>)\n")
			for t in skill.DOCS[1:] do fmt.printfln("- %s: %s", t.name, t.about)
		}
		return
	}
	if len(args) == 2 && args[1] == "spec" {
		fmt.print(lang.SPEC)
		return
	}
	if len(args) < 3 do usage()
	switch args[1] {
	case "eval":
		eval(args[2], args[3:])
	case "lint":
		_, spr := load(args[2])
		r := lint.report(&spr)
		fmt.print(r if r != "" else "check: nothing found\n")
	case "info":
		_, spr := load(args[2])
		print_info(&spr, has_flag(args[3:], "--bounds"))
	case "look":
		_, spr := load(args[2])
		print_look(&spr, args[3:])
	case "png":
		if len(args) < 4 do usage()
		_, spr := load(args[2])
		frame, layer := view_flags(&spr, args[4:])
		scale := flag_int(args[4:], "--scale", 1)
		rgba, w, h := view.composite(&spr, frame, layer), spr.w, spr.h
		if has_flag(args[4:], "--strip") do rgba, w, h = view.strip(&spr, view.all_frames(&spr), layer, gap = 1)
		else if has_flag(args[4:], "--onion") do rgba = view.onion(&spr, frame, layer)
		if bg, ok := flag_str(args[4:], "--bg"); ok {
			// preview on a background colour, the sprite itself is untouched
			c, cok := parse_rgb(bg)
			if !cok do fail("--bg %s: use rrggbb (quote it as '#rrggbb': an unquoted # starts a shell comment)", bg)
			for i := 0; i < len(rgba); i += 4 {
				a := int(rgba[i + 3])
				for ch in 0 ..< 3 do rgba[i + ch] = u8((int(rgba[i + ch]) * a + int(c[ch]) * (255 - a)) / 255)
				rgba[i + 3] = 255
			}
		}
		if !view.write_png(args[3], rgba, w, h, scale) do fail("%s: could not write PNG", args[3])
	case "export":
		if len(args) < 4 do usage()
		_, spr := load(args[2])
		if msg := mcp.export_file(&spr, args[3], flag_int(args[4:], "--scale", 1)); msg != "" do fail("%s", msg)
	case "copy":
		if len(args) < 4 do usage()
		_, spr := load(args[2])
		save(args[3], &spr)
	case "demo":
		spr := demo()
		save(args[2], &spr)
	case:
		usage()
	}
}

usage :: proc() -> ! {
	fmt.eprint(USAGE)
	os.exit(2)
}

fail :: proc(format: string, args: ..any) -> ! {
	fmt.eprintfln(format, ..args)
	os.exit(1)
}

// Returns the file bytes too: the sprite borrows from them.
load :: proc(path: string) -> ([]u8, doc.Sprite) {
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil do fail("%s: %v", path, err)
	spr, aerr := ase.read(data)
	if aerr != .None do fail("%s: %v", path, aerr)
	return data, spr
}

save :: proc(path: string, spr: ^doc.Sprite) {
	if err := os.write_entire_file(path, ase.write(spr)); err != nil do fail("%s: %v", path, err)
}

eval :: proc(path: string, args: []string) {
	script_path := "-"
	if len(args) > 0 && !strings.has_prefix(args[0], "--") do script_path = args[0]
	src_bytes: []u8
	rerr: os.Error
	if script_path == "-" {
		src_bytes, rerr = os.read_entire_file(os.stdin, context.allocator)
	} else {
		src_bytes, rerr = os.read_entire_file(script_path, context.allocator)
	}
	if rerr != nil do fail("%s: %v", script_path, rerr)

	spr: doc.Sprite
	// --new: start over (the script begins with `sprite`); a rebuild leaves no .bak behind
	fresh := has_flag(args, "--new")
	old, on_disk := []u8{}, os.exists(path)
	if on_disk && fresh {
		data, derr := os.read_entire_file(path, context.allocator)
		if derr != nil do fail("%s: %v", path, derr)
		old = data
	} else if on_disk {
		old, spr = load(path)
	}
	exists := on_disk && !fresh
	st := lang.State{spr = &spr, has_sprite = exists}
	if exists {
		// start on the top paintable layer
		for l, i in spr.layers do if l.kind == .Normal do st.layer = i
	}
	if err, failed := lang.run(&st, string(src_bytes)).?; failed {
		name := "script" if script_path == "-" else script_path
		fail("%s:%d:%d: %s\nnothing was written", name, err.line, err.col, err.msg)
	}
	if !st.has_sprite do fail("%s doesn't exist: start the script with `sprite W H [indexed|rgba|gray]`", path)

	if on_disk && !fresh {
		if err := os.write_entire_file(strings.concatenate({path, ".bak"}), old); err != nil do fail("%s.bak: %v", path, err)
	}
	doc.trim_cels(&spr) // cels shrink back after erases
	save(path, &spr)

	r := st.report
	if has_flag(args, "--quiet") {
		fmt.printfln("OK %d statement%s", r.statements, "" if r.statements == 1 else "s")
	} else {
		fmt.print(lang.summary(&spr, &r))
		if len(r.regions) > 0 do fmt.printf("; regions: %s", strings.join(r.regions[:], " "))
		fmt.println()
	}
	for w in r.warnings do fmt.println("warning:", w)
	if !has_flag(args, "--no-check") do fmt.print(lint.report(&spr)) // lone pixels, colour budget, shimmer...
	if has_flag(args, "--look") do print_look(&spr, args, st.frame)
}

// The text view of look and eval --look: --frame, --layer, --bare, or --crop for a grid block.
print_look :: proc(spr: ^doc.Sprite, args: []string, default_frame := 0) {
	frame, layer := view_flags(spr, args, default_frame)
	rgba := view.composite(spr, frame, layer)
	if crop, ok := flag_str(args, "--crop"); ok {
		// a paste-ready `grid X Y ... end` block for that rectangle
		r, rok := parse_rect(crop)
		block, bok := view.crop_block(spr, rgba, r[0], r[1], r[2], r[3])
		if !rok || !bok do fail("--crop %s: use x,y,w,h inside the %dx%d canvas", crop, spr.w, spr.h)
		fmt.print(block)
	} else {
		fmt.print(view.grid(spr, rgba, bare = has_flag(args, "--bare")))
	}
}

has_flag :: proc(args: []string, name: string) -> bool {
	for a in args do if a == name do return true
	return false
}

flag_str :: proc(args: []string, name: string) -> (string, bool) {
	for a, i in args do if a == name {
		if i + 1 >= len(args) do fail("%s needs a value", name)
		return args[i + 1], true
	}
	return "", false
}

flag_int :: proc(args: []string, name: string, default: int) -> int {
	s, ok := flag_str(args, name)
	if !ok do return default
	n, nok := strconv.parse_int(s)
	if !nok do fail("%s: not a number: %s", name, s)
	return n
}

view_flags :: proc(spr: ^doc.Sprite, args: []string, default_frame := 0) -> (frame, layer: int) {
	frame = flag_int(args, "--frame", default_frame)
	if frame < 0 || frame >= len(spr.frames) do fail("--frame %d: sprite has %d frames", frame, len(spr.frames))
	layer = -1
	if name, ok := flag_str(args, "--layer"); ok {
		found: bool
		layer, found = doc.find_layer(spr, name)
		if !found do fail("--layer %s: no such layer", name)
	}
	return
}

print_info :: proc(spr: ^doc.Sprite, bounds := false) {
	// indexed palettes reserve an entry for transparency: it is not a colour of the budget
	ncolors, plus := len(spr.palette), ""
	if spr.mode == .Indexed && int(spr.transparent_index) < ncolors do ncolors, plus = ncolors - 1, " (+ transparent)"
	fmt.printfln("%dx%d %v, %d colors%s, %d frames", spr.w, spr.h, spr.mode, ncolors, plus, len(spr.frames))
	fmt.println("layers:")
	for l, i in spr.layers {
		spaces := "                "
		indent := spaces[:min(int(l.child_level) * 2, len(spaces))]
		hidden := "" if l.flags & doc.LAYER_VISIBLE != 0 else " hidden"
		fmt.printfln("  %d %s%s (%v) blend=%v opacity=%d%s", i, indent, l.name, l.kind, view.Blend(l.blend), l.opacity, hidden)
	}
	fmt.println("frames:")
	for fr, i in spr.frames {
		fmt.printf("  %d %dms:", i, fr.duration)
		for c in fr.cels {
			switch c.kind {
			case .Image: fmt.printf(" L%d@%d,%d %dx%d", c.layer, c.x, c.y, c.image.w, c.image.h)
			case .Linked: fmt.printf(" L%d->f%d", c.layer, c.link)
			case .Tilemap: fmt.printf(" L%d tilemap", c.layer)
			}
		}
		for rc in fr.raw do fmt.printf(" [%04x]", rc.type)
		fmt.println()
	}
	if bounds {
		fmt.println("bounds (opaque pixels of each frame):")
		for f in 0 ..< len(spr.frames) {
			rgba := view.composite(spr, f)
			x0, y0, x1, y1 := spr.w, spr.h, -1, -1
			for y in 0 ..< spr.h do for x in 0 ..< spr.w do if rgba[(y * spr.w + x) * 4 + 3] != 0 {
				x0, y0, x1, y1 = min(x0, x), min(y0, y), max(x1, x), max(y1, y)
			}
			if x1 < 0 do fmt.printfln("  %d empty", f)
			else do fmt.printfln("  %d x=%d..%d y=%d..%d (%dx%d)", f, x0, x1, y0, y1, x1 - x0 + 1, y1 - y0 + 1)
		}
	}
	for t in spr.tags do fmt.printfln("tag %s %d-%d %v repeat=%d", t.name, t.from, t.to, t.dir, t.repeat)
	keys := doc.palette_keys(spr)
	fmt.print("keys:")
	for i in 0 ..< len(spr.palette) {
		k, ok := keys.key_of[i]
		if !ok do continue
		c := spr.palette[i].rgba
		fmt.printf(" %c=#%02x%02x%02x", k, c[0], c[1], c[2])
		if c[3] != 255 do fmt.printf("%02x", c[3])
	}
	fmt.println()
}

// A 2-frame blob drawn only with raster ops and covered by the compositing fixtures.
demo :: proc() -> doc.Sprite {
	spr := doc.new_sprite(24, 24, .Indexed) // palette: 0 transparent, 1..16 PICO-8
	BLACK, NAVY, RED, CREAM, GREEN :: 1, 2, 9, 8, 12
	append(&spr.layers, doc.Layer{name = "shade", flags = doc.LAYER_VISIBLE | doc.LAYER_EDITABLE, blend = u16(view.Blend.Multiply), opacity = 160})
	append(&spr.frames, doc.Frame{duration = 200})
	append(&spr.tags, doc.Tag{name = "idle", from = 0, to = 1})

	for f in 0 ..< 2 {
		body := raster.make_mask(spr.w, spr.h)
		raster.ellipse(body, 4, 7 + f, 16, 14 - f) // frame 1 squashes down a pixel
		raster.paint(&spr, 0, f, body, {GREEN, 0, 0, 0})
		raster.paint(&spr, 0, f, raster.outline(body), {BLACK, 0, 0, 0})

		hat := raster.make_mask(spr.w, spr.h)
		raster.polygon(hat, {{8, 8 + f}, {16, 8 + f}, {12, 1 + f}})
		raster.paint(&spr, 0, f, hat, {RED, 0, 0, 0})

		eyes := raster.make_mask(spr.w, spr.h)
		raster.rect(eyes, 8, 12 + f, 2, 3)
		raster.rect(eyes, 14, 12 + f, 2, 3)
		raster.paint(&spr, 0, f, eyes, {CREAM, 0, 0, 0})

		mouth := raster.make_mask(spr.w, spr.h)
		raster.line(mouth, 10, 17, 13, 18)
		raster.paint(&spr, 0, f, mouth, {BLACK, 0, 0, 0})

		right := raster.make_mask(spr.w, spr.h)
		raster.rect(right, 13, 0, 11, 24)
		raster.intersect(right, body)
		raster.paint(&spr, 1, f, right, {NAVY, 0, 0, 0})
	}
	return spr
}

// "rrggbb" or "#rrggbb"
parse_rgb :: proc(s: string) -> (c: [3]u8, ok: bool) {
	hex := strings.trim_prefix(s, "#")
	if len(hex) != 6 do return
	v := strconv.parse_u64_of_base(hex, 16) or_return
	return {u8(v >> 16), u8(v >> 8), u8(v)}, true
}

parse_rect :: proc(s: string) -> (r: [4]int, ok: bool) {
	parts := strings.split(s, ",", context.temp_allocator)
	if len(parts) != 4 do return
	for p, i in parts {
		r[i] = strconv.parse_int(strings.trim_space(p)) or_return
	}
	return r, true
}
