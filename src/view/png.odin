package view

import "base:runtime"
import "core:c"
import "core:strings"
import stbi "vendor:stb/image"

// Write RGBA pixels as a PNG, upscaled `scale` times (nearest neighbour).
// ponytail: stb's writer needs vendor/stb/lib built for the platform
// (it ships for macOS); write our own encoder for WASM.
write_png :: proc(path: string, rgba: []u8, w, h: int, scale := 1) -> bool {
	s := max(scale, 1)
	pixels := upscale(rgba, w, h, s)
	cpath := strings.clone_to_cstring(path, context.temp_allocator)
	return stbi.write_png(cpath, i32(w * s), i32(h * s), 4, raw_data(pixels), c.ptrdiff_t(w * s * 4)) != 0
}

// PNG bytes in memory (for MCP image replies).
encode_png :: proc(rgba: []u8, w, h: int, scale := 1) -> []u8 {
	s := max(scale, 1)
	pixels := upscale(rgba, w, h, s)
	out := make([dynamic]u8)
	collect :: proc "c" (ctx: rawptr, data: rawptr, size: i32) {
		context = runtime.default_context()
		buf := (^[dynamic]u8)(ctx)
		append(buf, ..([^]u8)(data)[:size])
	}
	stbi.write_png_to_func(collect, &out, i32(w * s), i32(h * s), 4, raw_data(pixels), c.ptrdiff_t(w * s * 4))
	return out[:]
}

// Nearest-neighbour upscale by an integer factor.
upscale :: proc(rgba: []u8, w, h, s: int) -> []u8 {
	if s <= 1 do return rgba
	out := make([]u8, w * s * h * s * 4, context.temp_allocator)
	for y in 0 ..< h * s do for x in 0 ..< w * s {
		copy(out[(y * w * s + x) * 4:][:4], rgba[((y / s) * w + x / s) * 4:][:4])
	}
	return out
}
