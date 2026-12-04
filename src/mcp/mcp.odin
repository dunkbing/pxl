// MCP server over stdio (JSON-RPC 2.0, one message per line).
// Four tools: eval, look, tx, export. Each file gets a session that keeps the
// sprite, named regions, the current layer/frame and undo snapshots.
package mcp

import "core:encoding/base64"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strconv"
import "core:strings"
import "../ase"
import "../doc"
import "../lang"
import "../lint"
import "../raster"
import "../skill"
import "../view"

VERSION :: "0.2.3"
GRID_MAX :: 64 // eval/look reply with a text grid up to this size

Snapshot :: struct {
	tag:   string,
	bytes: []u8,
}

Session :: struct {
	path:         string,
	spr:          doc.Sprite,
	exists:       bool, // the sprite has content (loaded or created)
	saved:        []u8, // what is on disk as far as we know (to detect outside edits)
	backed_up:    bool,
	regions:      map[string]raster.Mask,
	layer, frame: int,
	undo:         [dynamic]Snapshot, // automatic, one per eval
	tags:         [dynamic]Snapshot, // named with tx snap
}

root: string
sessions: map[string]^Session

serve :: proc() {
	err: os.Error
	root, err = os.get_working_directory(context.allocator)
	if err != nil do return
	root, _ = filepath.clean(root, context.allocator)
	buf := make([dynamic]u8)
	chunk: [65536]u8
	for {
		n, rerr := os.read(os.stdin, chunk[:])
		if n <= 0 || rerr != nil do return
		append(&buf, ..chunk[:n])
		for {
			nl := slice.linear_search(buf[:], '\n') or_break
			line := strings.clone(string(buf[:nl]))
			remove_range(&buf, 0, nl + 1)
			if len(strings.trim_space(line)) > 0 do handle(line)
			free_all(context.temp_allocator)
		}
	}
}

send :: proc(s: string) {
	os.write_string(os.stdout, s)
	os.write_string(os.stdout, "\n")
}

jstr :: proc(s: string) -> string {
	b, _ := json.marshal(s, allocator = context.temp_allocator)
	return string(b)
}

handle :: proc(line: string) {
	v, perr := json.parse_string(line, parse_integers = true, allocator = context.temp_allocator)
	if perr != nil {
		send(`{"jsonrpc":"2.0","id":null,"error":{"code":-32700,"message":"parse error"}}`)
		return
	}
	msg, is_obj := v.(json.Object)
	if !is_obj do return
	method, _ := msg["method"].(json.String)
	id_val, has_id := msg["id"]
	if !has_id do return // notification (e.g. notifications/initialized)
	id_bytes, _ := json.marshal(id_val, allocator = context.temp_allocator)
	id := string(id_bytes)

	switch method {
	case "initialize":
		send(fmt.tprintf(`{{"jsonrpc":"2.0","id":%s,"result":{{"protocolVersion":"2025-06-18","capabilities":{{"tools":{{}},"resources":{{}}}},"serverInfo":{{"name":"pxl","version":"%s"}},"instructions":%s}}}}`, id, VERSION, jstr(INSTRUCTIONS)))
	case "ping":
		send(fmt.tprintf(`{{"jsonrpc":"2.0","id":%s,"result":{{}}}}`, id))
	case "resources/list":
		send(fmt.tprintf(`{{"jsonrpc":"2.0","id":%s,"result":{{"resources":%s}}}}`, id, resources_json()))
	case "resources/read":
		params, _ := msg["params"].(json.Object)
		uri, _ := params["uri"].(json.String)
		name := strings.trim_prefix(string(uri), "pxl://skill/")
		if d, ok := skill.find(name); ok && strings.has_prefix(string(uri), "pxl://skill/") {
			send(fmt.tprintf(`{{"jsonrpc":"2.0","id":%s,"result":{{"contents":[{{"uri":%s,"mimeType":"text/markdown","text":%s}}]}}}}`, id, jstr(string(uri)), jstr(d.text)))
		} else {
			send(fmt.tprintf(`{{"jsonrpc":"2.0","id":%s,"error":{{"code":-32002,"message":%s}}}}`, id, jstr(fmt.tprintf("unknown resource %s", uri))))
		}
	case "tools/list":
		send(fmt.tprintf(`{{"jsonrpc":"2.0","id":%s,"result":{{"tools":%s}}}}`, id, tools_json()))
	case "tools/call":
		params, _ := msg["params"].(json.Object)
		name, _ := params["name"].(json.String)
		args, _ := params["arguments"].(json.Object)
		content, is_error := call(name, args)
		send(fmt.tprintf(`{{"jsonrpc":"2.0","id":%s,"result":{{"content":%s,"isError":%v}}}}`, id, content, is_error))
	case:
		send(fmt.tprintf(`{{"jsonrpc":"2.0","id":%s,"error":{{"code":-32601,"message":%s}}}}`, id, jstr(fmt.tprintf("unknown method %s", method))))
	}
}

INSTRUCTIONS :: `pxl edits .aseprite files headlessly. Before drawing, read the pixel-art skill: MCP resource pxl://skill/SKILL (topics: pxl://skill/pxl-recipes, craft, color, characters, animation, tiles, review), or run "pxl skill [topic]" in a shell. Loop: eval a small batch -> read the grid it returns -> fix (bare: true once you know the keys). Rows of the grid are valid input for a grid block (same keys). Files stay compatible with Aseprite; if the user edits a file in Aseprite, pxl reloads it on the next call.
Craft (what makes pixel art look AI-made): 4-16 colours as hue-shifted ramps; one light direction everywhere; shade away from the light (R - shift(R,-2,-2)), never darken every edge (pillow shading); 1 px outlines with even steps and no L-shaped doubles; centre symmetric parts on one column (odd widths on an odd circle); no lone pixels except deliberate highlights; texture in 2-4 px clusters; no anti-aliasing on the outer edge; dither only large areas. Check the silhouette with look mode png.`

tools_json :: proc() -> string {
	return strings.join(strings.split_lines(fmt.tprintf(`[
{{"name":"eval","description":%s,"inputSchema":{{"type":"object","properties":{{"file":{{"type":"string","description":"path to a .aseprite file (created if missing; the script must then start with sprite)"}},"code":{{"type":"string"}},"look":{{"type":"boolean","description":"reply with the frame as a text grid (default true)"}},"bare":{{"type":"boolean","description":"grid rows only, no rulers or legend: ~30%% fewer tokens; use once you know the keys"}},"new":{{"type":"boolean","description":"start over: replace the file with what the script draws (it must begin with sprite); an error keeps the old file"}},"check":{{"type":"boolean","description":"append checks: lone pixels, colour budget, near-duplicate colours, shimmer between frames, feet off the baseline (default true)"}}}},"required":["file","code"]}}}},
{{"name":"look","description":"See a sprite. mode grid: text, one key per pixel, with rulers and a legend (cheap, exact). png: an image (scale defaults to fit ~256px). strip: every frame side by side. onion: this frame over the previous (red) and next (green) frames, to check motion.","inputSchema":{{"type":"object","properties":{{"file":{{"type":"string"}},"mode":{{"type":"string","enum":["grid","png","strip","onion"]}},"crop":{{"type":"string","description":"x,y,w,h: reply with a paste-ready grid X Y ... end block for that rectangle"}},"frame":{{"type":"integer"}},"layer":{{"type":"string"}},"scale":{{"type":"integer"}},"bare":{{"type":"boolean","description":"grid mode: rows only, no rulers or legend (~30%% fewer tokens; rows paste straight into a grid block)"}}}},"required":["file"]}}}},
{{"name":"tx","description":"Snapshots. undo: revert the last eval. snap: save a named snapshot. restore: go back to one. list: show them.","inputSchema":{{"type":"object","properties":{{"file":{{"type":"string"}},"op":{{"type":"string","enum":["undo","snap","restore","list"]}},"tag":{{"type":"string"}}}},"required":["file","op"]}}}},
{{"name":"export","description":"Write game-ready files. .gif: animation. .png: the image, or a horizontal sheet plus an Aseprite-style .json atlas when there are several frames.","inputSchema":{{"type":"object","properties":{{"file":{{"type":"string"}},"out":{{"type":"string"}},"scale":{{"type":"integer"}}}},"required":["file","out"]}}}}
]`, jstr("Run a pxl script on a sprite: atomic (any error changes nothing), saves the file, replies with what changed and the current frame as a grid.\n" + lang.SPEC)), context.temp_allocator), "", context.temp_allocator)
}

text :: proc(s: string) -> string {
	return fmt.tprintf(`[{{"type":"text","text":%s}}]`, jstr(s))
}

image :: proc(caption: string, png: []u8) -> string {
	b64 := base64.encode(png, allocator = context.temp_allocator)
	return fmt.tprintf(`[{{"type":"text","text":%s}},{{"type":"image","data":"%s","mimeType":"image/png"}}]`, jstr(caption), b64)
}

str_arg :: proc(args: json.Object, key: string) -> (string, bool) {
	s, ok := args[key].(json.String)
	return string(s), ok
}

bool_arg :: proc(args: json.Object, key: string) -> bool {
	v, _ := args[key].(json.Boolean)
	return bool(v)
}

int_arg :: proc(args: json.Object, key: string, default: int) -> int {
	#partial switch v in args[key] {
	case json.Integer: return int(v)
	case json.Float: return int(v)
	}
	return default
}

call :: proc(name: string, args: json.Object) -> (content: string, is_error: bool) {
	file, ok := str_arg(args, "file")
	if !ok do return text("missing 'file'"), true
	s, serr := session(file)
	if serr != "" do return text(serr), true
	note := sync(s)

	switch name {
	case "eval":
		code, has_code := str_arg(args, "code")
		if !has_code do return text("missing 'code'"), true
		return eval(s, code, args, note)
	case "look":
		return look(s, args, note)
	case "tx":
		return tx(s, args)
	case "export":
		out, has_out := str_arg(args, "out")
		if !has_out do return text("missing 'out'"), true
		if !s.exists do return text("nothing to export: the file doesn't exist yet"), true
		abs_out, perr := resolve(out)
		if perr != "" do return text(perr), true
		if strings.has_suffix(abs_out, ".png") { // a sheet also writes a .json atlas next to it
			if _, jerr := resolve(strings.concatenate({strings.trim_suffix(abs_out, ".png"), ".json"}, context.temp_allocator)); jerr != "" do return text(jerr), true
		}
		scale := int_arg(args, "scale", 1)
		if msg := export_file(&s.spr, abs_out, scale); msg != "" do return text(msg), true
		return text(fmt.tprintf("wrote %s (%d frames, scale %d)", out, len(s.spr.frames), scale)), false
	}
	return text(fmt.tprintf("unknown tool %s", name)), true
}

// Paths are resolved against the directory the server started in, and must stay inside it.
resolve :: proc(path: string) -> (string, string) {
	p := path
	if !filepath.is_abs(p) do p, _ = filepath.join({root, p}, context.temp_allocator)
	p, _ = filepath.clean(p, context.temp_allocator)
	sep := filepath.SEPARATOR_STRING
	prefix := strings.concatenate({strings.trim_suffix(root, sep), sep}, context.temp_allocator)
	if p != root && !strings.has_prefix(p, prefix) {
		return "", fmt.tprintf("%s is outside the workspace (%s)", path, root)
	}
	if link := symlink_in(p); link != "" {
		return "", fmt.tprintf("%s goes through the symlink %s, which could lead outside the workspace: use the real path", path, link)
	}
	return strings.clone(p), ""
}

// The first part of p below root that is a symlink, or "". Text checks can't see where a link
// points, so links are refused rather than followed (root itself may be one, e.g. /tmp on macOS).
symlink_in :: proc(p: string) -> string {
	cur := root
	for part in strings.split(strings.trim_prefix(p, root), filepath.SEPARATOR_STRING, context.temp_allocator) {
		if part == "" do continue
		cur, _ = filepath.join({cur, part}, context.temp_allocator)
		fi, err := os.lstat(cur, context.temp_allocator)
		if err != nil do break // the rest doesn't exist yet, so it can't be a link
		if fi.type == .Symlink do return strings.trim_prefix(strings.trim_prefix(cur, root), filepath.SEPARATOR_STRING)
	}
	return ""
}

session :: proc(file: string) -> (^Session, string) {
	path, err := resolve(file)
	if err != "" do return nil, err
	if !strings.has_suffix(path, ".aseprite") && !strings.has_suffix(path, ".ase") do return nil, fmt.tprintf("%s: use a .aseprite file", file)
	if s, ok := sessions[path]; ok do return s, ""
	s := new(Session)
	s.path = path
	s.regions = make(map[string]raster.Mask)
	sessions[path] = s
	return s, ""
}

// Pick up the file as it is on disk if it changed outside pxl (e.g. saved in Aseprite).
sync :: proc(s: ^Session) -> string {
	data, err := os.read_entire_file(s.path, context.allocator)
	if err != nil do return ""
	if s.exists && slice.equal(data, s.saved) do return ""
	spr, aerr := ase.read(data)
	if aerr != .None do return fmt.tprintf("warning: %s on disk can't be read (%v); keeping pxl's copy\n", s.path, aerr)
	was := s.exists
	s.spr, s.saved, s.exists = spr, data, true
	s.layer, s.frame = top_layer(&s.spr), 0
	return "note: reloaded the file (it changed outside pxl)\n" if was else ""
}

top_layer :: proc(spr: ^doc.Sprite) -> int {
	top := 0
	for l, i in spr.layers do if l.kind == .Normal do top = i
	return top
}

save :: proc(s: ^Session) -> string {
	doc.trim_cels(&s.spr) // cels shrink back after erases
	if !s.backed_up && s.saved != nil {
		bak := strings.concatenate({s.path, ".bak"}, context.temp_allocator)
		if link := symlink_in(bak); link != "" do return fmt.tprintf("%s is a symlink: not writing the backup through it", link)
		if err := os.write_entire_file(bak, s.saved); err != nil do return fmt.tprintf("can't write %s.bak: %v", s.path, err)
	}
	s.backed_up = true
	data := ase.write(&s.spr)
	if err := os.write_entire_file(s.path, data); err != nil do return fmt.tprintf("can't write %s: %v", s.path, err)
	s.saved = data
	return ""
}

eval :: proc(s: ^Session, code: string, args: json.Object, note: string) -> (string, bool) {
	before := ase.write(&s.spr) if s.exists else nil
	saved_regions := make(map[string]raster.Mask)
	for k, v in s.regions do saved_regions[k] = v

	// new: true starts over (the script begins with `sprite`); an error still restores the old sprite
	fresh := bool_arg(args, "new")
	if fresh {
		s.spr = {}
		s.regions = make(map[string]raster.Mask)
		s.layer, s.frame = 0, 0
	}
	st := lang.State{spr = &s.spr, has_sprite = s.exists && !fresh, layer = s.layer, frame = s.frame, regions = s.regions}
	if err, failed := lang.run(&st, code).?; failed {
		// roll back: sprite and regions as they were
		if before != nil do s.spr, _ = ase.read(before)
		else do s.spr = {}
		s.regions = saved_regions
		lines := strings.split_lines(code, context.temp_allocator)
		src := lines[err.line - 1] if err.line - 1 < len(lines) else ""
		caret := strings.concatenate({strings.repeat(" ", max(err.col - 1, 0), context.temp_allocator), "^"}, context.temp_allocator)
		return text(fmt.tprintf("%sline %d:%d: %s\n  %s\n  %s\nnothing was changed", note, err.line, err.col, err.msg, src, caret)), true
	}
	if before != nil {
		append(&s.undo, Snapshot{bytes = before})
		if len(s.undo) > 50 do ordered_remove(&s.undo, 0)
	}
	s.regions = st.regions
	s.layer, s.frame, s.exists = st.layer, st.frame, true
	if fresh do s.backed_up = true // a rebuild from scratch leaves no .bak (undo still has the old sprite)
	if msg := save(s);msg != "" do return text(msg), true

	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, note)
	r := st.report
	strings.write_string(&b, lang.summary(&s.spr, &r))
	fmt.sbprintf(&b, "\nnow on layer '%s', frame %d of %d", s.spr.layers[s.layer].name, s.frame, len(s.spr.frames))
	if len(s.regions) > 0 {
		names := make([dynamic]string, context.temp_allocator)
		for k in s.regions do append(&names, k)
		slice.sort(names[:])
		fmt.sbprintf(&b, "; regions: %s", strings.join(names[:], " ", context.temp_allocator))
	}
	strings.write_byte(&b, '\n')
	for w in r.warnings do fmt.sbprintfln(&b, "warning: %s", w)
	if check, ok := args["check"].(json.Boolean); !ok || bool(check) do strings.write_string(&b, lint.report(&s.spr))
	want_look := true
	if v, ok := args["look"].(json.Boolean); ok do want_look = bool(v)
	if want_look {
		if s.spr.w <= GRID_MAX && s.spr.h <= GRID_MAX {
			strings.write_string(&b, view.grid(&s.spr, view.composite(&s.spr, s.frame), bare = bool_arg(args, "bare")))
		} else {
			strings.write_string(&b, "(sprite larger than 64x64: use look with a png)\n")
		}
	}
	return text(strings.to_string(b)), false
}

look :: proc(s: ^Session, args: json.Object, note: string) -> (string, bool) {
	if !s.exists do return text("the file doesn't exist yet: eval a script starting with `sprite W H`"), true
	spr := &s.spr
	frame := int_arg(args, "frame", s.frame)
	if frame < 0 || frame >= len(spr.frames) do return text(fmt.tprintf("frame %d: sprite has %d frames", frame, len(spr.frames))), true
	layer := -1
	if name, ok := str_arg(args, "layer"); ok {
		found: bool
		layer, found = doc.find_layer(spr, name)
		if !found do return text(fmt.tprintf("no layer '%s'", name)), true
	}
	mode, _ := str_arg(args, "mode")
	fit := max(1, 256 / max(spr.w, spr.h))
	scale := clamp(int_arg(args, "scale", fit), 1, 32)
	switch mode {
	case "png":
		png := view.encode_png(view.composite(spr, frame, layer), spr.w, spr.h, scale)
		return image(fmt.tprintf("%sframe %d at %dx", note, frame, scale), png), false
	case "strip":
		rgba, w, h := view.strip(spr, view.all_frames(spr), layer, gap = 1)
		png := view.encode_png(rgba, w, h, scale)
		return image(fmt.tprintf("%s%d frames, left to right, at %dx", note, len(spr.frames), scale), png), false
	case "onion":
		png := view.encode_png(view.onion(spr, frame, layer), spr.w, spr.h, scale)
		return image(fmt.tprintf("%sframe %d with the previous frame (red) and next frame (green) underneath, at %dx", note, frame, scale), png), false
	}
	if crop, ok := str_arg(args, "crop"); ok {
		r: [4]int
		parts := strings.split(crop, ",", context.temp_allocator)
		valid := len(parts) == 4
		if valid do for p, i in parts {
			n, nok := strconv.parse_int(strings.trim_space(p))
			r[i] = n
			valid &&= nok
		}
		block, bok := "", false
		if valid do block, bok = view.crop_block(spr, view.composite(spr, frame, layer), r[0], r[1], r[2], r[3])
		if !bok do return text(fmt.tprintf("crop %q: use \"x,y,w,h\" inside the %dx%d canvas", crop, spr.w, spr.h)), true
		return text(strings.concatenate({note, block}, context.temp_allocator)), false
	}
	return text(strings.concatenate({note, view.grid(spr, view.composite(spr, frame, layer), bare = bool_arg(args, "bare"))}, context.temp_allocator)), false
}

tx :: proc(s: ^Session, args: json.Object) -> (string, bool) {
	op, _ := str_arg(args, "op")
	tag, _ := str_arg(args, "tag")
	switch op {
	case "undo":
		if len(s.undo) == 0 do return text("nothing to undo"), true
		snap := pop(&s.undo)
		s.spr, _ = ase.read(snap.bytes)
		if msg := save(s); msg != "" do return text(msg), true
		return text(fmt.tprintf("undid the last eval (%d more undo steps)", len(s.undo))), false
	case "snap":
		if tag == "" do return text("snap needs a tag"), true
		if !s.exists do return text("nothing to snapshot yet"), true
		append(&s.tags, Snapshot{tag = strings.clone(tag), bytes = ase.write(&s.spr)})
		return text(fmt.tprintf("saved snapshot '%s'", tag)), false
	case "restore":
		#reverse for snap in s.tags {
			if snap.tag != tag do continue
			if s.exists do append(&s.undo, Snapshot{bytes = ase.write(&s.spr)})
			s.spr, _ = ase.read(snap.bytes)
			if msg := save(s); msg != "" do return text(msg), true
			return text(fmt.tprintf("restored '%s' (undo reverts this)", tag)), false
		}
		return text(fmt.tprintf("no snapshot '%s'", tag)), true
	case "list":
		names := make([dynamic]string, context.temp_allocator)
		for snap in s.tags do append(&names, snap.tag)
		return text(fmt.tprintf("snapshots: %v; undo steps: %d", names[:], len(s.undo))), false
	}
	return text("op must be undo, snap, restore or list"), true
}

export_file :: proc(spr: ^doc.Sprite, out: string, scale_arg: int) -> string {
	scale := clamp(scale_arg, 1, 64)
	switch {
	case strings.has_suffix(out, ".gif"):
		frames := make([]view.Gif_Frame, len(spr.frames), context.temp_allocator)
		for &f, i in frames do f = {view.upscale(view.composite(spr, i), spr.w, spr.h, scale), int(spr.frames[i].duration)}
		data, err := view.encode_gif(frames, spr.w * scale, spr.h * scale)
		if err != "" do return err
		if werr := os.write_entire_file(out, data); werr != nil do return fmt.tprintf("%s: %v", out, werr)
	case strings.has_suffix(out, ".png"):
		rgba, w, h := view.strip(spr, view.all_frames(spr))
		if !view.write_png(out, rgba, w, h, scale) do return fmt.tprintf("%s: could not write PNG", out)
		if len(spr.frames) > 1 {
			json_path := strings.concatenate({strings.trim_suffix(out, ".png"), ".json"}, context.temp_allocator)
			if werr := os.write_entire_file(json_path, view.sheet_json(spr, filepath.base(out), scale)); werr != nil do return fmt.tprintf("%s: %v", json_path, werr)
		}
	case:
		return "export to .png (image, or sheet + json) or .gif"
	}
	return ""
}

resources_json :: proc() -> string {
	b := strings.builder_make(context.temp_allocator)
	strings.write_byte(&b, '[')
	for d, i in skill.DOCS {
		if i > 0 do strings.write_byte(&b, ',')
		fmt.sbprintf(&b, `{{"uri":%s,"name":%s,"description":%s,"mimeType":"text/markdown"}}`, jstr(fmt.tprintf("pxl://skill/%s", d.name)), jstr(fmt.tprintf("pixel-art skill: %s", d.name)), jstr(d.about))
	}
	strings.write_byte(&b, ']')
	return strings.to_string(b)
}
