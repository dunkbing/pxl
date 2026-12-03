package view

import "core:fmt"
import "core:strings"
import "../doc"

// Frames side by side, left to right: w*n x h RGBA.
strip :: proc(spr: ^doc.Sprite, frames: []int, layer := -1, gap := 0) -> (rgba: []u8, w, h: int) {
	n := len(frames)
	w, h = spr.w * n + gap * max(n - 1, 0), spr.h
	rgba = make([]u8, w * h * 4)
	for f, i in frames {
		img := composite(spr, f, layer)
		ox := i * (spr.w + gap)
		for y in 0 ..< spr.h {
			copy(rgba[(y * w + ox) * 4:][:spr.w * 4], img[y * spr.w * 4:][:spr.w * 4])
		}
	}
	return
}

all_frames :: proc(spr: ^doc.Sprite) -> []int {
	out := make([]int, len(spr.frames), context.temp_allocator)
	for &f, i in out do f = i
	return out
}

// Atlas for a horizontal sheet, in Aseprite's `--format json-array` shape,
// so engines and importers that read Aseprite sheets read this too.
// Sizes are in the exported image's pixels: a sheet written at scale 4 has 4x rects.
sheet_json :: proc(spr: ^doc.Sprite, image_name: string, scale := 1) -> string {
	w, h := spr.w * scale, spr.h * scale
	b := strings.builder_make()
	strings.write_string(&b, "{ \"frames\": [\n")
	for fr, i in spr.frames {
		fmt.sbprintf(&b, "  {{ \"filename\": \"%d\", \"frame\": {{ \"x\": %d, \"y\": 0, \"w\": %d, \"h\": %d }, \"rotated\": false, \"trimmed\": false, ", i, i * w, w, h)
		fmt.sbprintf(&b, "\"spriteSourceSize\": {{ \"x\": 0, \"y\": 0, \"w\": %d, \"h\": %d }, \"sourceSize\": {{ \"w\": %d, \"h\": %d }, \"duration\": %d }%s\n",
			w, h, w, h, fr.duration, "," if i + 1 < len(spr.frames) else "")
	}
	fmt.sbprintf(&b, " ],\n \"meta\": {{ \"app\": \"pxl\", \"image\": %q, \"format\": \"RGBA8888\", \"size\": {{ \"w\": %d, \"h\": %d }, \"scale\": \"%d\",\n  \"frameTags\": [", image_name, w * len(spr.frames), h, scale)
	DIRS := [doc.Tag_Dir]string{.Forward = "forward", .Reverse = "reverse", .Ping_Pong = "pingpong", .Ping_Pong_Reverse = "pingpong_reverse"}
	for t, i in spr.tags {
		fmt.sbprintf(&b, "%s\n   {{ \"name\": %q, \"from\": %d, \"to\": %d, \"direction\": %q }", "," if i > 0 else "", t.name, t.from, t.to, DIRS[t.dir])
	}
	strings.write_string(&b, "\n  ]\n }\n}\n")
	return strings.to_string(b)
}
