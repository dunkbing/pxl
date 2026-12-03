package lang

import "core:math"

// Hue-shifted colour ramps, dark to light.
// ponytail: HSV heuristics tuned by eye against the research notes
// (research/pixel-art-craft.md); move to OKLCH if ramps look uneven.

HSV :: struct {
	h, s, v: f64, // h in degrees, s and v 0..1
}

to_hsv :: proc(c: [4]u8) -> HSV {
	r, g, b := f64(c[0]) / 255, f64(c[1]) / 255, f64(c[2]) / 255
	hi, lo := max(r, g, b), min(r, g, b)
	d := hi - lo
	h := 0.0
	switch {
	case d == 0: h = 0
	case hi == r: h = 60 * math.mod((g - b) / d, 6)
	case hi == g: h = 60 * ((b - r) / d + 2)
	case: h = 60 * ((r - g) / d + 4)
	}
	if h < 0 do h += 360
	return {h, 0 if hi == 0 else d / hi, hi}
}

from_hsv :: proc(c: HSV) -> [4]u8 {
	h := math.mod(c.h, 360)
	if h < 0 do h += 360
	s, v := clamp(c.s, 0, 1), clamp(c.v, 0, 1)
	k := proc(n, h, s, v: f64) -> u8 {
		k := math.mod(n + h / 60, 6)
		return u8(math.round((v - v * s * max(0, min(k, 4 - k, 1))) * 255))
	}
	return {k(5, h, s, v), k(3, h, s, v), k(1, h, s, v), 255}
}

// Move hue `from` toward `to` along the shorter arc by at most `deg`.
hue_toward :: proc(from, to, deg: f64) -> f64 {
	d := math.mod(to - from + 540, 360) - 180
	if abs(d) <= deg do return to
	return from + math.sign(d) * deg
}

// n colours from `dark` to `light`: hue along the shorter arc, value linear,
// saturation lifted mid-ramp (ramps read flat when saturation is linear).
ramp_between :: proc(dark, light: [4]u8, n: int, out: [][4]u8) {
	a, b := to_hsv(dark), to_hsv(light)
	if a.s < 0.02 do a.h = b.h // greys have no hue of their own
	if b.s < 0.02 do b.h = a.h
	dh := math.mod(b.h - a.h + 540, 360) - 180
	for i in 0 ..< n {
		t := f64(i) / f64(n - 1)
		c := HSV{a.h + dh * t, a.s + (b.s - a.s) * t, a.v + (b.v - a.v) * t}
		c.s += 0.12 * (1 - (2 * t - 1) * (2 * t - 1)) * (1 if c.s > 0.05 else 0)
		out[i] = from_hsv(c)
	}
	out[0], out[n - 1] = dark, light
}

// n colours around `base` (base is the middle one). Each step darker turns
// ~14° toward blue-violet and loses ~22% value; each step lighter turns ~12°
// toward yellow, closes ~35% of the gap to white and loses a little saturation.
// Steps are fixed, so a 3-key ramp is gentle and a 7-key ramp reaches further.
ramp_around :: proc(base: [4]u8, n: int, out: [][4]u8) {
	c := to_hsv(base)
	mid := (n - 1) / 2
	for i in 0 ..< n {
		k := f64(i - mid) // steps from the base: negative = darker
		s := c
		if c.s > 0.05 do s.h = hue_toward(c.h, 250 if k < 0 else 55, (14 if k < 0 else 12) * abs(k))
		if k < 0 {
			s.v = c.v * math.pow(0.78, -k)
			if c.s > 0.05 do s.s = min(1, c.s + 0.06 * -k) // greys stay grey
		} else {
			s.v = 1 - (1 - c.v) * math.pow(0.65, k)
			s.s = c.s * math.pow(0.88, k)
		}
		out[i] = from_hsv(s)
	}
	out[mid] = base
}
