// Layer blending, from the W3C "Compositing and Blending Level 1" spec.
// Mode numbers are Aseprite's (the layer chunk's blend field).
package view

import "core:math"

Blend :: enum u16 {
	Normal, Multiply, Screen, Overlay, Darken, Lighten, Color_Dodge, Color_Burn,
	Hard_Light, Soft_Light, Difference, Exclusion, Hue, Saturation, Color, Luminosity,
	Addition, Subtract, Divide,
}

// Aseprite's 8-bit multiply: a*b/255, rounded.
mul_un8 :: proc(a, b: int) -> int {
	t := a * b + 0x80
	return ((t >> 8) + t) >> 8
}

// Source `s` over backdrop `b`, with `opacity` (0..255) applied to s.
blend_px :: proc(b, s: [4]u8, opacity: int, mode: Blend) -> [4]u8 {
	sa8 := mul_un8(int(s[3]), opacity)
	if sa8 == 0 do return b
	if b[3] == 0 do return {s[0], s[1], s[2], u8(sa8)}

	Cb := [3]f64{f64(b[0]), f64(b[1]), f64(b[2])} / 255
	Cs := [3]f64{f64(s[0]), f64(s[1]), f64(s[2])} / 255
	ab, as := f64(b[3]) / 255, f64(sa8) / 255

	mixed: [3]f64
	switch mode {
	case .Hue: mixed = set_lum(set_sat(Cs, sat(Cb)), lum(Cb))
	case .Saturation: mixed = set_lum(set_sat(Cb, sat(Cs)), lum(Cb))
	case .Color: mixed = set_lum(Cs, lum(Cb))
	case .Luminosity: mixed = set_lum(Cb, lum(Cs))
	case .Normal, .Multiply, .Screen, .Overlay, .Darken, .Lighten, .Color_Dodge, .Color_Burn,
	     .Hard_Light, .Soft_Light, .Difference, .Exclusion, .Addition, .Subtract, .Divide:
		for i in 0 ..< 3 do mixed[i] = separable(mode, Cb[i], Cs[i])
	}

	// How much of the blend result replaces the source colour. W3C says `ab`;
	// Aseprite mixes normal and blend results by ab, then again by ab*as,
	// which works out to ab + ab*as - ab*ab*as. Same thing over an opaque backdrop.
	// Derived from Aseprite's output (testdata/blend.aseprite, view_test.odin).
	k := ab + ab * as - ab * ab * as
	ao := as + ab * (1 - as)
	out: [4]u8
	for i in 0 ..< 3 {
		cs := Cs[i] + (mixed[i] - Cs[i]) * k
		co := (as * cs + ab * Cb[i] * (1 - as)) / ao
		out[i] = u8(math.round(clamp(co, 0, 1) * 255))
	}
	out[3] = u8(math.round(ao * 255))
	return out
}

separable :: proc(mode: Blend, b, s: f64) -> f64 {
	#partial switch mode {
	case .Multiply: return b * s
	case .Screen: return b + s - b * s
	case .Overlay: return separable(.Hard_Light, s, b)
	case .Darken: return min(b, s)
	case .Lighten: return max(b, s)
	case .Color_Dodge:
		if b == 0 do return 0
		if s == 1 do return 1
		return min(1, b / (1 - s))
	case .Color_Burn:
		if b == 1 do return 1
		if s == 0 do return 0
		return 1 - min(1, (1 - b) / s)
	case .Hard_Light:
		if s <= 0.5 do return b * 2 * s
		return separable(.Screen, b, 2 * s - 1)
	case .Soft_Light:
		d := ((16 * b - 12) * b + 4) * b if b <= 0.25 else math.sqrt(b)
		if s <= 0.5 do return b - (1 - 2 * s) * b * (1 - b)
		return b + (2 * s - 1) * (d - b)
	case .Difference: return abs(b - s)
	case .Exclusion: return b + s - 2 * b * s
	case .Addition: return min(1, b + s)
	case .Subtract: return max(0, b - s)
	case .Divide:
		if b == 0 do return 0
		if b >= s do return 1
		return b / s
	}
	return s // Normal
}

lum :: proc(c: [3]f64) -> f64 {
	return 0.3 * c[0] + 0.59 * c[1] + 0.11 * c[2]
}

clip_color :: proc(c: [3]f64) -> [3]f64 {
	l := lum(c)
	n := min(c[0], c[1], c[2])
	x := max(c[0], c[1], c[2])
	c := c
	if n < 0 do c = l + (c - l) * l / (l - n)
	if x > 1 do c = l + (c - l) * (1 - l) / (x - l)
	return c
}

set_lum :: proc(c: [3]f64, l: f64) -> [3]f64 {
	return clip_color(c + (l - lum(c)))
}

sat :: proc(c: [3]f64) -> f64 {
	return max(c[0], c[1], c[2]) - min(c[0], c[1], c[2])
}

set_sat :: proc(c: [3]f64, s: f64) -> [3]f64 {
	lo, hi := min(c[0], c[1], c[2]), max(c[0], c[1], c[2])
	if hi <= lo do return {}
	out: [3]f64
	for i in 0 ..< 3 {
		switch c[i] {
		case hi: out[i] = s
		case lo: out[i] = 0
		case: out[i] = (c[i] - lo) * s / (hi - lo)
		}
	}
	return out
}
