// The pxl drawing language. One statement per line, run top to bottom:
//
//   sprite 24 24 indexed          new sprite (only when the file doesn't exist)
//   color g #8ccf63               bind key `g` to a palette colour (adds it if missing)
//   layer body blend=multiply opacity=160 hidden    select (or create) a layer
//   frame 1 from 0 dur=120        select frame 1, creating it as a copy of frame 0
//   head = ellipse(4, 6, 16, 14)  name a region
//   fill head & ~edge(head) g     paint a region with a key or #hex colour
//   erase rect(0, 0, 2, 2)
//   grid 4 2 mirror name=slime    text grid at (4,2); '.' leaves a pixel, '_' erases
//     ..gg
//     .gGG
//   end
//   ramp abcd #2a1a2e #ffe8a0     bind 4 keys to a hue-shifted ramp, dark to light
//   ramp abcde #c0503a            ... or around a base colour (the middle key)
//   flip head h                   mirror a region left-right (v: up-down)
//   copy arm 5 0 from=body frame=0   stamp opaque pixels of a region, shifted
//   move 0 -1                     shift this layer's cel in this frame
//   tag idle 0 3 pingpong
//   let hy = 22                   a variable; numbers take arithmetic: rect(hx+1, hy*2, 3, 3)
//   def leg hx hy key ... end     a reusable block; `leg 16 22 l` runs it
//   for fr in 1..5 ... end        run a block once per value
//
// Regions combine left to right with & (and), | (or), - (minus); ~ inverts;
// parentheses group. Shapes: rect ellipse circle line poly flood color layer all
// outline edge side rim shift checker bayer. A statement either applies fully or the whole
// script fails: the caller discards the sprite on error.
package lang

import "core:fmt"
import "core:slice"
import "core:strconv"
import "core:strings"
import "../doc"
import "../raster"
import "../view"

Error :: struct {
	line, col: int,
	msg:       string,
}

Report :: struct {
	statements: int,
	painted:    map[[2]int]int, // (layer, frame) -> pixels painted
	erased:     map[[2]int]int, // (layer, frame) -> pixels erased
	regions:    [dynamic]string,
	warnings:   [dynamic]string,
}

State :: struct {
	spr:          ^doc.Sprite,
	has_sprite:   bool, // false: the script must start with `sprite`
	fresh:        bool, // `sprite` just made it: the first `layer NAME` renames the empty default layer
	layer, frame: int,
	regions:      map[string]raster.Mask,
	report:       Report,
	vars:         map[string]string, // let / for / def arguments: name -> value as source text
	defs:         map[string]Def,
	depth:        int, // def calls in progress
}

// `def NAME PARAMS ... end`: lines of this script, run again by `NAME ARGS`.
Def :: struct {
	params:     []string,
	body:       []string,
	first_line: int, // line number of body[0]
}

MAX_SIZE :: 1024

COMMANDS :: []string{"sprite", "color", "ramp", "layer", "frame", "fill", "erase", "grid", "flip", "copy", "move", "offset", "canvas", "tag", "let", "def", "for", "palette", "remap", "rotate", "scale"}
MAX_STEPS :: 100_000 // statements one script may run, loops and calls included
MAX_DEPTH :: 32
MAX_LOOP :: 4096 // values one for may run (an empty body never reaches MAX_STEPS)
SHAPES :: []string{"rect", "ellipse", "circle", "line", "poly", "flood", "color", "layer", "all", "outline", "edge", "side", "rim", "shift", "checker", "bayer", "thin", "text"}
DIRS :: []string{"left", "right", "top", "bottom", "top_left", "top_right", "bottom_left", "bottom_right"}

// ---------------------------------------------------------------- tokens

Token_Kind :: enum {
	End,
	Ident,
	Number,
	Hex, // #rrggbb or #rrggbbaa
	String, // "quoted"
	Punct,
}

Token :: struct {
	kind: Token_Kind,
	text: string,
	col:  int, // 1-based
}

tokenize :: proc(line: string, line_no: int) -> (toks: [dynamic]Token, err: Maybe(Error)) {
	toks = make([dynamic]Token, context.temp_allocator)
	i := 0
	for i < len(line) {
		c := line[i]
		start := i
		switch {
		case c == ' ' || c == '\t' || c == '\r':
			i += 1
			continue
		case c == '/' && i + 1 < len(line) && line[i + 1] == '/':
			return
		case is_alpha(c):
			for i < len(line) && (is_alpha(line[i]) || is_digit(line[i])) do i += 1
			append(&toks, Token{.Ident, line[start:i], start + 1})
		case is_digit(c):
			for i < len(line) && is_digit(line[i]) do i += 1
			append(&toks, Token{.Number, line[start:i], start + 1})
		case c == '#' && i + 1 < len(line) && is_hex(line[i + 1]):
			i += 1
			for i < len(line) && is_hex(line[i]) do i += 1
			n := i - start - 1
			if n != 6 && n != 8 do return toks, Error{line_no, start + 1, fmt.tprintf("colour %s: use #rrggbb or #rrggbbaa", line[start:i])}
			append(&toks, Token{.Hex, line[start:i], start + 1})
		case c == '"':
			i += 1
			for i < len(line) && line[i] != '"' do i += 1
			if i >= len(line) do return toks, Error{line_no, start + 1, "unclosed string"}
			i += 1
			append(&toks, Token{.String, line[start + 1:i - 1], start + 1})
		case:
			i += 1
			append(&toks, Token{.Punct, line[start:i], start + 1})
		}
	}
	return
}

is_alpha :: proc(c: u8) -> bool {return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_'}
is_digit :: proc(c: u8) -> bool {return c >= '0' && c <= '9'}
is_hex :: proc(c: u8) -> bool {return is_digit(c) || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')}

// ---------------------------------------------------------------- run

// Runs `src` against `st`. On error the sprite is half-edited: discard it.
run :: proc(st: ^State, src: string) -> (err: Maybe(Error)) {
	if st.regions == nil do st.regions = make(map[string]raster.Mask)
	if st.vars == nil do st.vars = make(map[string]string, context.temp_allocator)
	if st.defs == nil do st.defs = make(map[string]Def, context.temp_allocator)
	return run_lines(st, strings.split_lines(src, context.temp_allocator), 1)
}

// `lines` start at line number `first`: def bodies and loops run again with their own numbers.
run_lines :: proc(st: ^State, lines: []string, first: int) -> (err: Maybe(Error)) {
	for i := 0; i < len(lines); i += 1 {
		toks := tokenize(lines[i], first + i) or_return
		if len(toks) == 0 do continue
		p := Parser{toks = toks[:], line = first + i, st = st}
		head := p.toks[0]
		if st.report.statements >= MAX_STEPS do return fail(&p, head, "the script runs more than %d statements: is a loop or def call too large?", MAX_STEPS)
		block := head.kind == .Ident && (head.text == "grid" || head.text == "def" || head.text == "for")
		if head.text != "def" do substitute(&p)
		if block {
			end := block_end(lines, i)
			if end < 0 do return fail(&p, head, "%s has no closing `end` line", head.text)
			body := lines[i + 1:end]
			switch head.text {
			case "grid": statement_grid(&p, body, first + i + 1) or_return
			case "def": statement_def(&p, body, first + i + 1) or_return
			case "for": statement_for(&p, body, first + i + 1) or_return
			}
			i = end
		} else {
			statement(&p) or_return
		}
		st.report.statements += 1
	}
	return nil
}

// Index of the `end` line closing the block that opens at lines[open], or -1.
// A grid ends at the first `end` (its rows are pixels, not statements); def and for nest.
block_end :: proc(lines: []string, open: int) -> int {
	if first_word(lines[open]) == "grid" {
		for j in open + 1 ..< len(lines) do if strings.trim_space(lines[j]) == "end" do return j
		return -1
	}
	depth := 1
	for j := open + 1; j < len(lines); j += 1 {
		switch first_word(lines[j]) {
		case "end":
			depth -= 1
			if depth == 0 do return j
		case "def", "for": depth += 1
		case "grid":
			j = block_end(lines, j)
			if j < 0 do return -1
		}
	}
	return -1
}

first_word :: proc(line: string) -> string {
	s := strings.trim_space(line)
	for c, i in s do if c == ' ' || c == '\t' || c == '/' do return s[:i]
	return s
}

// Replace variable names with their values. Not the statement word itself, nor the name
// that `let`/`for` binds or that `NAME = REGION` assigns.
substitute :: proc(p: ^Parser) {
	if len(p.st.vars) == 0 do return
	out := make([dynamic]Token, context.temp_allocator)
	for t, i in p.toks {
		keep := i == 0 || (i == 1 && (p.toks[0].text == "let" || p.toks[0].text == "for"))
		v, is_var := p.st.vars[t.text]
		if keep || t.kind != .Ident || !is_var {
			append(&out, t)
			continue
		}
		vt, _ := tokenize(v, p.line)
		for x in vt do append(&out, Token{x.kind, x.text, t.col})
	}
	p.toks = out[:]
}

// A name for let/for/def: 2+ characters so it never shadows a one-character palette key.
check_var_name :: proc(p: ^Parser, t: Token, what: string) -> Maybe(Error) {
	if t.kind != .Ident do return fail(p, t, "expected %s, got %s", what, describe(t))
	if len(t.text) < 2 do return fail(p, t, "%s '%s': use 2+ characters, one-character words are palette keys", what, t.text)
	if slice_has(COMMANDS, t.text) || slice_has(SHAPES, t.text) || t.text == "end" || t.text == "in" do return fail(p, t, "%s '%s' is a pxl word: pick another name", what, t.text)
	return nil
}

// def NAME PARAM...: remember the body; `NAME ARG...` runs it (see call_def).
statement_def :: proc(p: ^Parser, body: []string, first_line: int) -> Maybe(Error) {
	st := p.st
	if !st.has_sprite do return no_sprite(p, p.toks[0])
	next(p)
	name := next(p)
	check_var_name(p, name, "a def name") or_return
	params := make([dynamic]string, context.temp_allocator)
	for peek(p).kind != .End {
		t := next(p)
		check_var_name(p, t, "a parameter name") or_return
		if slice_has(params[:], t.text) do return fail(p, t, "parameter '%s' appears twice", t.text)
		append(&params, t.text)
	}
	st.defs[name.text] = Def{params[:], body, first_line}
	return nil
}

call_def :: proc(p: ^Parser, head: Token, d: Def) -> Maybe(Error) {
	st := p.st
	args := make([]string, len(d.params), context.temp_allocator)
	for &a, i in args {
		t := peek(p)
		switch {
		case t.kind == .End:
			return fail(p, t, "%s needs %d arguments (%s), got %d", head.text, len(d.params), strings.join(d.params, " ", context.temp_allocator), i)
		case t.kind == .Number || is_punct(t, "-") || is_punct(t, "("):
			a = fmt.tprint(expect_int(p, "a number") or_return)
		case t.kind == .String:
			next(p)
			a = fmt.tprintf("\"%s\"", t.text)
		case:
			next(p)
			a = t.text
		}
	}
	if t := peek(p); t.kind != .End do return fail(p, t, "%s takes %d arguments (%s)", head.text, len(d.params), strings.join(d.params, " ", context.temp_allocator))
	if st.depth >= MAX_DEPTH do return fail(p, head, "%s: calls nest more than %d deep (does it call itself?)", head.text, MAX_DEPTH)
	st.depth += 1
	defer st.depth -= 1
	err := with_vars(st, d.params, args, d.body, d.first_line)
	if e, failed := err.?; failed {
		e.msg = fmt.tprintf("%s (in %s, called on line %d)", e.msg, head.text, p.line)
		return e
	}
	return nil
}

// Run `body` with names bound to values, then put the previous values back.
with_vars :: proc(st: ^State, names, values: []string, body: []string, first_line: int) -> Maybe(Error) {
	old := make([]Maybe(string), len(names), context.temp_allocator)
	for n, i in names {
		if v, ok := st.vars[n]; ok do old[i] = v
		st.vars[n] = values[i]
	}
	defer for n, i in names {
		if v, ok := old[i].?; ok do st.vars[n] = v
		else do delete_key(&st.vars, n)
	}
	return run_lines(st, body, first_line)
}

// for NAME in A..B: run the body for A, A+1 ... B (or down, when B < A).
statement_for :: proc(p: ^Parser, body: []string, first_line: int) -> Maybe(Error) {
	if !p.st.has_sprite do return no_sprite(p, p.toks[0])
	next(p)
	name := next(p)
	check_var_name(p, name, "a loop variable") or_return
	if t := next(p); t.text != "in" do return fail(p, t, "expected `in`: for %s in 0..5", name.text)
	a := expect_int(p, "the first value") or_return
	if !(is_punct(next(p), ".") && is_punct(next(p), ".")) do return fail(p, peek(p), "expected `..` between the first and last value: for %s in 0..5", name.text)
	b := expect_int(p, "the last value") or_return
	expect_end(p) or_return
	if abs(b - a) >= MAX_LOOP do return fail(p, p.toks[0], "for runs at most %d values, %d..%d has %d", MAX_LOOP, a, b, abs(b - a) + 1)
	step := 1 if b >= a else -1
	for v := a; ; v += step {
		if e, failed := with_vars(p.st, {name.text}, {fmt.tprint(v)}, body, first_line).?; failed {
			e.msg = fmt.tprintf("%s (when %s = %d)", e.msg, name.text, v)
			return e
		}
		if v == b do break
	}
	return nil
}

Parser :: struct {
	toks: []Token,
	pos:  int,
	line: int,
	st:   ^State,
}

peek :: proc(p: ^Parser, ahead := 0) -> Token {
	i := p.pos + ahead
	if i < len(p.toks) do return p.toks[i]
	col := 1
	if len(p.toks) > 0 do col = p.toks[len(p.toks) - 1].col + len(p.toks[len(p.toks) - 1].text)
	return Token{.End, "", col}
}

next :: proc(p: ^Parser) -> Token {
	t := peek(p)
	if p.pos < len(p.toks) do p.pos += 1
	return t
}

is_punct :: proc(t: Token, s: string) -> bool {
	return t.kind == .Punct && t.text == s
}

fail :: proc(p: ^Parser, at: Token, format: string, args: ..any) -> Maybe(Error) {
	return Error{p.line, at.col, fmt.tprintf(format, ..args)}
}

expect_int :: proc(p: ^Parser, what: string) -> (n: int, err: Maybe(Error)) {
	if is_punct(peek(p), "(") { // arithmetic goes in parentheses here: move (dx*2) 0
		next(p)
		n = parse_arith(p) or_return
		if c := next(p); !is_punct(c, ")") do return 0, fail(p, c, "expected ')', got %s", describe(c))
		return
	}
	neg := false
	t := next(p)
	if is_punct(t, "-") {
		neg = true
		t = next(p)
	}
	if t.kind != .Number do return 0, fail(p, t, "expected %s (a number), got %s", what, describe(t))
	v, _ := strconv.parse_int(t.text, 10)
	return -v if neg else v, nil
}

// arith := term (('+' | '-') term)*; term := factor (('*' | '/' | '%') factor)*;
// factor := '-' factor | NUMBER | '(' arith ')'. Integers; / rounds toward zero.
parse_arith :: proc(p: ^Parser) -> (n: int, err: Maybe(Error)) {
	factor :: proc(p: ^Parser) -> (n: int, err: Maybe(Error)) {
		t := next(p)
		switch {
		case is_punct(t, "-"): return -(factor(p) or_return), nil
		case is_punct(t, "("):
			n = parse_arith(p) or_return
			if c := next(p); !is_punct(c, ")") do return 0, fail(p, c, "expected ')', got %s", describe(c))
			return
		case t.kind == .Number:
			v, _ := strconv.parse_int(t.text, 10)
			return v, nil
		}
		hint := " (variables are set with `let NAME = ...`, `for` or a def's parameters)" if t.kind == .Ident else ""
		return 0, fail(p, t, "expected a number, got %s%s", describe(t), hint)
	}
	term :: proc(p: ^Parser) -> (n: int, err: Maybe(Error)) {
		n = factor(p) or_return
		for {
			op := peek(p)
			if !(is_punct(op, "*") || is_punct(op, "/") || is_punct(op, "%")) do return
			next(p)
			rhs := factor(p) or_return
			if op.text != "*" && rhs == 0 do return 0, fail(p, op, "division by zero")
			switch op.text {
			case "*": n *= rhs
			case "/": n /= rhs
			case "%": n %%= rhs // floored, so (fr-1) % 6 wraps to 5 for frame 0
			}
		}
	}
	n = term(p) or_return
	for {
		op := peek(p)
		if !(is_punct(op, "+") || is_punct(op, "-")) do return
		next(p)
		rhs := term(p) or_return
		n = n + rhs if op.text == "+" else n - rhs
	}
}

expect_end :: proc(p: ^Parser) -> Maybe(Error) {
	if t := peek(p); t.kind != .End do return fail(p, t, "unexpected %s", describe(t))
	return nil
}

describe :: proc(t: Token) -> string {
	switch t.kind {
	case .End: return "end of line"
	case .String: return fmt.tprintf("\"%s\"", t.text)
	case .Ident, .Number, .Hex, .Punct:
	}
	return fmt.tprintf("'%s'", t.text)
}

// Name-ish token: identifier, quoted string or number (layer "Layer 1", tag 3).
expect_name :: proc(p: ^Parser, what: string) -> (string, Maybe(Error)) {
	t := next(p)
	if t.kind != .Ident && t.kind != .String && t.kind != .Number do return "", fail(p, t, "expected %s, got %s", what, describe(t))
	return t.text, nil
}

did_you_mean :: proc(word: string, options: []string) -> string {
	best, best_d := "", 3
	for o in options {
		d := strings.levenshtein_distance(word, o, context.temp_allocator)
		if d < best_d do best, best_d = o, d
	}
	return fmt.tprintf(" (did you mean '%s'?)", best) if best != "" else ""
}

// ---------------------------------------------------------------- statements

statement :: proc(p: ^Parser) -> Maybe(Error) {
	st := p.st
	head := peek(p)
	if head.kind == .Ident && is_punct(peek(p, 1), "=") {
		if !st.has_sprite do return no_sprite(p, head)
		p.pos += 2
		m := parse_expr(p) or_return
		expect_end(p) or_return
		key := head.text
		if key not_in st.regions {
			key = strings.clone(key)
			append(&st.report.regions, key)
		}
		st.regions[key] = m
		return nil
	}
	if head.kind != .Ident do return fail(p, head, "expected a statement, got %s", describe(head))
	next(p)
	if head.text == "sprite" do return statement_sprite(p, head)
	if !st.has_sprite do return no_sprite(p, head)
	if d, ok := st.defs[head.text]; ok do return call_def(p, head, d)

	switch head.text {
	case "let":
		// let NAME = 22 | (hy+2)*3 | a key, layer or region name
		name := next(p)
		check_var_name(p, name, "a variable name") or_return
		if eq := next(p); !is_punct(eq, "=") do return fail(p, eq, "expected '=': let %s = 22", name.text)
		v := peek(p)
		value: string
		if v.kind == .Ident || v.kind == .Hex || v.kind == .String || (v.kind == .Punct && peek(p, 1).kind == .End && !is_punct(v, "(") && !is_punct(v, "-")) {
			next(p)
			value = fmt.tprintf("\"%s\"", v.text) if v.kind == .String else v.text
		} else {
			value = fmt.tprint(parse_arith(p) or_return)
		}
		expect_end(p) or_return
		st.vars[strings.clone(name.text, context.temp_allocator)] = strings.clone(value, context.temp_allocator)
		return nil

	case "color":
		key_tok := next(p)
		key := key_char(key_tok)
		if key == 0 do return fail(p, key_tok, "expected a key: one of %s", doc.KEYS)
		hex := next(p)
		if hex.kind != .Hex do return fail(p, hex, "expected a #rrggbb colour, got %s", describe(hex))
		expect_end(p) or_return
		return bind_key(p, key_tok, key, parse_hex(hex.text))

	case "layer":
		name := expect_name(p, "a layer name") or_return
		idx, found := doc.find_layer(st.spr, name)
		if !found && st.fresh && len(st.spr.layers) == 1 && !layer_has_cels(st.spr, 0) {
			st.spr.layers[0].name = strings.clone(name) // name the empty default layer instead of adding one
			idx, found = 0, true
		}
		st.fresh = false
		if !found {
			append(&st.spr.layers, doc.Layer{name = strings.clone(name), flags = doc.LAYER_VISIBLE | doc.LAYER_EDITABLE, opacity = 255})
			idx = len(st.spr.layers) - 1
		}
		l := &st.spr.layers[idx]
		for peek(p).kind != .End {
			opt := next(p)
			switch {
			case opt.text == "hidden": l.flags &~= doc.LAYER_VISIBLE
			case opt.text == "visible": l.flags |= doc.LAYER_VISIBLE
			case opt.text == "blend" && is_punct(peek(p), "="):
				next(p)
				mode := next(p)
				b, ok := blend_by_name(mode.text)
				if !ok do return fail(p, mode, "unknown blend mode '%s'%s", mode.text, did_you_mean(mode.text, BLEND_NAMES))
				l.blend = u16(b)
			case opt.text == "opacity" && is_punct(peek(p), "="):
				next(p)
				v := expect_int(p, "opacity") or_return
				if v < 0 || v > 255 do return fail(p, opt, "opacity must be 0..255")
				l.opacity = u8(v)
			case:
				return fail(p, opt, "unknown layer option %s: use blend=MODE, opacity=N, hidden, visible", describe(opt))
			}
		}
		st.layer = idx
		return nil

	case "frame":
		at := peek(p)
		n := expect_int(p, "a frame number") or_return
		nframes := len(st.spr.frames)
		if n < 0 || n > nframes do return fail(p, at, "frame %d: the sprite has %d frames (0..%d), so the next new one is %d", n, nframes, nframes - 1, nframes)
		src := -1
		dur := -1
		for peek(p).kind != .End {
			opt := next(p)
			switch {
			case opt.text == "from":
				src_at := peek(p)
				src = expect_int(p, "a frame to copy") or_return
				if src < 0 || src >= nframes do return fail(p, src_at, "frame %d doesn't exist", src)
				if n < nframes do return fail(p, opt, "`from` only applies when creating a frame (next new one is %d)", nframes)
			case opt.text == "dur" && is_punct(peek(p), "="):
				next(p)
				dur = expect_int(p, "a duration in ms") or_return
				if dur <= 0 || dur > 65535 do return fail(p, opt, "dur must be 1..65535 ms")
			case:
				return fail(p, opt, "unknown frame option %s: use from N, dur=MS", describe(opt))
			}
		}
		if n == nframes {
			fr := doc.Frame{duration = 100}
			if src >= 0 do fr = copy_frame(st.spr, src)
			append(&st.spr.frames, fr)
		}
		if dur > 0 do st.spr.frames[n].duration = u16(dur)
		st.frame = n
		return nil

	case "fill", "erase":
		m := parse_expr(p) or_return
		c: doc.Color
		erase := head.text == "erase"
		if !erase {
			ct := next(p)
			c = resolve_color(p, ct) or_return
		}
		expect_end(p) or_return
		return paint(p, head, m, c, erase)

	case "ramp":
		// ramp KEYS #dark #light   or   ramp KEYS #base (base in the middle)
		kt := next(p)
		if kt.kind != .Ident && kt.kind != .Number && kt.kind != .String do return fail(p, kt, "expected the ramp's keys, dark to light, e.g. `ramp abcd #2a1a2e #ffe8a0`")
		keys := kt.text
		if len(keys) < 2 || len(keys) > 16 do return fail(p, kt, "a ramp needs 2..16 keys, got %d", len(keys))
		for i in 0 ..< len(keys) {
			if !doc.is_key_char(keys[i]) do return fail(p, kt, "'%c' can't be a key", keys[i])
			for j in 0 ..< i do if keys[j] == keys[i] do return fail(p, kt, "key '%c' appears twice", keys[i])
		}
		a := next(p)
		if a.kind != .Hex do return fail(p, a, "expected a #rrggbb colour, got %s", describe(a))
		colors := make([][4]u8, len(keys), context.temp_allocator)
		if b := peek(p); b.kind == .Hex {
			next(p)
			ramp_between(parse_hex(a.text), parse_hex(b.text), len(keys), colors)
		} else {
			ramp_around(parse_hex(a.text), len(keys), colors)
		}
		expect_end(p) or_return
		for i in 0 ..< len(keys) do bind_key(p, kt, keys[i], colors[i]) or_return
		return nil

	case "flip":
		m := parse_expr(p) or_return
		axis := next(p)
		if axis.text != "h" && axis.text != "v" do return fail(p, axis, "flip needs h (left-right) or v (up-down)")
		expect_end(p) or_return
		bx, by, bw, bh, any := raster.bbox(m)
		if !any {
			empty_region(p, head)
			return nil
		}
		px := make([dynamic]raster.Pixel, context.temp_allocator)
		empty := doc.transparent(st.spr)
		for y in 0 ..< st.spr.h do for x in 0 ..< st.spr.w do if raster.get(m, x, y) do append(&px, raster.Pixel{x, y, empty})
		for y in 0 ..< st.spr.h do for x in 0 ..< st.spr.w {
			if !raster.get(m, x, y) do continue
			tx, ty := x, y
			if axis.text == "h" do tx = bx + bx + bw - 1 - x
			else do ty = by + by + bh - 1 - y
			append(&px, raster.Pixel{tx, ty, doc.pixel_at(st.spr, st.layer, st.frame, x, y)})
		}
		return put(p, head, px[:])

	case "copy":
		// copy REGION DX DY [from=LAYER] [frame=N]: stamp the opaque pixels of the
		// region (from this or another layer/frame) shifted by DX, DY
		m := parse_expr(p) or_return
		dx := expect_int(p, "dx") or_return
		dy := expect_int(p, "dy") or_return
		src_layer, src_frame := st.layer, st.frame
		remap := make(map[doc.Color]doc.Color, context.temp_allocator)
		for peek(p).kind != .End {
			opt := next(p)
			if !is_punct(peek(p), "=") do return fail(p, opt, "unknown copy option %s: use from=LAYER, frame=N, remap=a:b,c:d", describe(opt))
			next(p)
			switch opt.text {
			case "remap":
				// remap=l:b,h:B: pixels of key l are stamped as b, h as B (near limb -> far limb)
				remap = parse_remap(p) or_return
			case "from":
				name := expect_name(p, "a layer name") or_return
				li, ok := doc.find_layer(st.spr, name)
				if !ok do return fail(p, opt, "no layer '%s'", name)
				src_layer = li
			case "frame":
				f_at := peek(p)
				src_frame = expect_int(p, "a frame") or_return
				if src_frame < 0 || src_frame >= len(st.spr.frames) do return fail(p, f_at, "frame %d doesn't exist", src_frame)
			case:
				return fail(p, opt, "unknown copy option '%s': use from=LAYER, frame=N, remap=a:b,c:d", opt.text)
			}
		}
		expect_end(p) or_return
		empty := doc.transparent(st.spr)
		px := make([dynamic]raster.Pixel, context.temp_allocator)
		for y in 0 ..< st.spr.h do for x in 0 ..< st.spr.w {
			if !raster.get(m, x, y) do continue
			c := doc.pixel_at(st.spr, src_layer, src_frame, x, y)
			if c == empty || (st.spr.mode != .Indexed && doc.to_rgba(st.spr, c)[3] == 0) do continue
			append(&px, raster.Pixel{x + dx, y + dy, remap[c] or_else c})
		}
		return put(p, head, px[:])

	case "palette":
		// palette NAME: bind keys 1..9, a.. to a preset palette
		t := next(p)
		for pr in PRESETS {
			if pr.name != t.text do continue
			expect_end(p) or_return
			for hex, i in pr.colors do bind_key(p, t, doc.KEYS[i + 1], parse_hex(hex)) or_return
			return nil
		}
		return fail(p, t, "unknown palette %s%s: one of %v", describe(t), did_you_mean(t.text, preset_names()), preset_names())

	case "remap":
		// remap a:b,c:d [everywhere]: recolour this layer+frame, or every layer and frame
		pairs := parse_remap(p) or_return
		everywhere := false
		if t := peek(p); t.kind == .Ident && t.text == "everywhere" {
			next(p)
			everywhere = true
		}
		expect_end(p) or_return
		n := 0
		for &fr, fi in st.spr.frames {
			if !everywhere && fi != st.frame do continue
			for &c in fr.cels {
				if c.kind != .Image || (!everywhere && c.layer != st.layer) do continue
				for y in 0 ..< c.image.h do for x in 0 ..< c.image.w {
					if to, ok := pairs[doc.image_get(c.image, st.spr.mode, x, y)]; ok {
						doc.image_set(c.image, st.spr.mode, x, y, to)
						n += 1
					}
				}
			}
		}
		if n == 0 do append(&st.report.warnings, fmt.tprintf("line %d: remap found no pixels of those colours: nothing changed", p.line))
		else do st.report.painted[{st.layer, st.frame}] += n
		return nil

	case "rotate":
		m := parse_expr(p) or_return
		at := peek(p)
		deg := expect_int(p, "an angle") or_return
		if deg != 90 && deg != 180 && deg != 270 do return fail(p, at, "rotate by 90, 180 or 270 (clockwise): other angles smear pixel art; redraw instead")
		expect_end(p) or_return
		return transform_region(p, head, m, deg, 1)

	case "scale":
		m := parse_expr(p) or_return
		at := peek(p)
		k := expect_int(p, "a factor") or_return
		if k < 2 || k > 8 do return fail(p, at, "scale by a whole factor 2..8 (nearest neighbour)")
		expect_end(p) or_return
		return transform_region(p, head, m, 0, k)

	case "offset":
		// offset DX DY: shift everything (all layers, all frames) and the named regions
		dx := expect_int(p, "dx") or_return
		dy := expect_int(p, "dy") or_return
		expect_end(p) or_return
		doc.offset_all(st.spr, dx, dy)
		shift_regions(st, dx, dy, st.spr.w, st.spr.h)
		return nil

	case "canvas":
		// canvas W H [ANCHOR]: resize; the anchor says where the art stays (default center).
		// canvas 40 40 bottom adds headroom above a character.
		w_at := peek(p)
		w := expect_int(p, "width") or_return
		h := expect_int(p, "height") or_return
		if w < 1 || h < 1 || w > MAX_SIZE || h > MAX_SIZE do return fail(p, w_at, "size %dx%d: each side must be 1..%d", w, h, MAX_SIZE)
		ax, ay := 1, 1 // halves: 0 = left/top, 1 = centre, 2 = right/bottom
		if t := peek(p); t.kind == .Ident {
			next(p)
			if t.text != "center" && !slice_has(DIRS, t.text) do return fail(p, t, "anchor must be center or one of %v", DIRS)
			if strings.contains(t.text, "left") do ax = 0
			if strings.contains(t.text, "right") do ax = 2
			if strings.contains(t.text, "top") do ay = 0
			if strings.contains(t.text, "bottom") do ay = 2
		}
		expect_end(p) or_return
		dx, dy := (w - st.spr.w) * ax / 2, (h - st.spr.h) * ay / 2
		doc.offset_all(st.spr, dx, dy)
		st.spr.w, st.spr.h = w, h
		shift_regions(st, dx, dy, w, h)
		return nil

	case "move":
		dx := expect_int(p, "dx") or_return
		dy := expect_int(p, "dy") or_return
		expect_end(p) or_return
		if cel := doc.get_cel(st.spr, st.layer, st.frame); cel != nil {
			cel.x += dx
			cel.y += dy
		}
		return nil

	case "tag":
		name := expect_name(p, "a tag name") or_return
		from_at := peek(p)
		from := expect_int(p, "first frame") or_return
		to := expect_int(p, "last frame") or_return
		if from < 0 || to < from || to >= len(st.spr.frames) do return fail(p, from_at, "tag frames %d..%d: the sprite has frames 0..%d", from, to, len(st.spr.frames) - 1)
		dir := doc.Tag_Dir.Forward
		if t := peek(p); t.kind == .Ident {
			next(p)
			switch t.text {
			case "forward": dir = .Forward
			case "reverse": dir = .Reverse
			case "pingpong": dir = .Ping_Pong
			case: return fail(p, t, "unknown direction '%s': forward, reverse or pingpong", t.text)
			}
		}
		expect_end(p) or_return
		for &t in st.spr.tags {
			if t.name == name {
				t.from, t.to, t.dir = u16(from), u16(to), dir
				return nil
			}
		}
		append(&st.spr.tags, doc.Tag{name = strings.clone(name), from = u16(from), to = u16(to), dir = dir})
		return nil
	}
	return fail(p, head, "unknown statement '%s'%s", head.text, did_you_mean(head.text, COMMANDS))
}

no_sprite :: proc(p: ^Parser, at: Token) -> Maybe(Error) {
	return fail(p, at, "no sprite yet: start the script with `sprite W H [indexed|rgba|gray]`")
}

statement_sprite :: proc(p: ^Parser, head: Token) -> Maybe(Error) {
	st := p.st
	if st.has_sprite do return fail(p, head, "`sprite` creates a new sprite, but one is already open (the file exists or `sprite` came earlier)")
	w_at := peek(p)
	w := expect_int(p, "width") or_return
	h := expect_int(p, "height") or_return
	if w < 1 || h < 1 || w > MAX_SIZE || h > MAX_SIZE do return fail(p, w_at, "size %dx%d: each side must be 1..%d", w, h, MAX_SIZE)
	mode := doc.Color_Mode.Indexed
	pico8 := false
	for peek(p).kind != .End {
		t := next(p)
		switch t.text {
		case "indexed": mode = .Indexed
		case "rgba", "rgb": mode = .RGBA
		case "gray", "grayscale": mode = .Grayscale
		case "pico8": pico8 = true
		case: return fail(p, t, "unknown sprite option %s: indexed, rgba, gray or pico8 (start with the PICO-8 palette)", describe(t))
		}
	}
	st.spr^ = doc.new_sprite(w, h, mode, pico8)
	st.has_sprite = true
	st.fresh = true
	st.layer, st.frame = 0, 0
	return nil
}

copy_frame :: proc(spr: ^doc.Sprite, src: int) -> doc.Frame {
	from := spr.frames[src]
	fr := doc.Frame{duration = from.duration}
	for c in from.cels {
		c := c
		if c.kind == .Image do c.image.pixels = clone(c.image.pixels)
		c.user_data = nil
		append(&fr.cels, c)
	}
	return fr
}

clone :: proc(b: []u8) -> []u8 {
	out := make([]u8, len(b))
	copy(out, b)
	return out
}

// `color k #hex`: give palette entry `#hex` the name `k`, adding the entry if
// the palette doesn't have that colour yet. The name is saved in the file.
bind_key :: proc(p: ^Parser, at: Token, key: u8, rgba: [4]u8) -> Maybe(Error) {
	spr := p.st.spr
	if old := doc.palette_keys(spr).index_of[key]; old >= 0 && spr.palette[old].rgba != rgba {
		c := spr.palette[old].rgba
		append(&p.st.report.warnings, fmt.tprintf("line %d: key '%c' was #%02x%02x%02x and now means another colour; pixels already drawn with it keep the old one", p.line, key, c[0], c[1], c[2]))
	}
	skip := int(spr.transparent_index) if spr.mode == .Indexed else -1
	idx := -1
	for e, i in spr.palette do if i != skip && e.rgba == rgba {
		idx = i
		break
	}
	if idx < 0 {
		if len(spr.palette) >= 256 do return fail(p, at, "palette is full (256 colours); bind the key to an existing colour")
		append(&spr.palette, doc.Palette_Entry{rgba = rgba})
		spr.ncolors = u16(len(spr.palette))
		idx = len(spr.palette) - 1
	}
	key_s := strings.clone(string([]u8{key}))
	for &e, i in spr.palette { // a key names one entry only
		if i != idx && e.has_name && e.name == key_s do e.has_name, e.name = false, ""
	}
	spr.palette[idx].has_name = true
	spr.palette[idx].name = key_s
	return nil
}

key_char :: proc(t: Token) -> u8 {
	if (t.kind == .Ident || t.kind == .Number || t.kind == .Punct) && len(t.text) == 1 && doc.is_key_char(t.text[0]) do return t.text[0]
	return 0
}

parse_hex :: proc(s: string) -> [4]u8 {
	v, _ := strconv.parse_u64_of_base(s[1:], 16)
	if len(s) == 7 do return {u8(v >> 16), u8(v >> 8), u8(v), 255}
	return {u8(v >> 24), u8(v >> 16), u8(v >> 8), u8(v)}
}

// A key or #hex as a pixel value in the sprite's colour mode.
resolve_color :: proc(p: ^Parser, t: Token) -> (c: doc.Color, err: Maybe(Error)) {
	spr := p.st.spr
	keys := doc.palette_keys(spr)
	rgba: [4]u8
	idx := -1
	if t.kind == .Hex {
		rgba = parse_hex(t.text)
		if spr.mode == .Indexed {
			skip := int(spr.transparent_index)
			for e, i in spr.palette do if i != skip && e.rgba == rgba {
				idx = i
				break
			}
			if idx < 0 {
				near := nearest(spr, rgba)
				hint := ""
				if k, ok := keys.key_of[near]; ok do hint = fmt.tprintf("; nearest is key '%c'", k)
				pc := spr.palette[near].rgba
				return c, fail(p, t, "%s is not in the palette%s (#%02x%02x%02x). Add it with `color KEY %s`", t.text, hint, pc[0], pc[1], pc[2], t.text)
			}
		}
	} else {
		k := key_char(t)
		if k == 0 || keys.index_of[k] < 0 {
			if t.kind == .End do return c, fail(p, t, "expected a colour: a palette key or #rrggbb")
			return c, fail(p, t, "%s is not a palette key. Bind one with `color KEY #rrggbb`", describe(t))
		}
		idx = keys.index_of[k]
		rgba = spr.palette[idx].rgba
	}
	switch spr.mode {
	case .Indexed: return {u8(idx), 0, 0, 0}, nil
	case .RGBA: return rgba, nil
	case .Grayscale: return {u8((int(rgba[0]) * 299 + int(rgba[1]) * 587 + int(rgba[2]) * 114) / 1000), rgba[3], 0, 0}, nil
	}
	return
}

nearest :: proc(spr: ^doc.Sprite, rgba: [4]u8) -> int {
	best, best_d := 0, max(int)
	for e, i in spr.palette {
		if spr.mode == .Indexed && i == int(spr.transparent_index) do continue
		d := 0
		for ch in 0 ..< 3 do d += (int(e.rgba[ch]) - int(rgba[ch])) * (int(e.rgba[ch]) - int(rgba[ch]))
		if d < best_d do best, best_d = i, d
	}
	return best
}

paint :: proc(p: ^Parser, at: Token, m: raster.Mask, c: doc.Color, erase: bool) -> Maybe(Error) {
	st := p.st
	// an erase counts the pixels that were there, not the size of the region
	if erase do count_opaque_in(st.spr, st.layer, st.frame, m, &st.report.erased)
	res := raster.erase(st.spr, st.layer, st.frame, m) if erase else raster.paint(st.spr, st.layer, st.frame, m, c)
	l := st.spr.layers[st.layer]
	switch res {
	case .None:
	case .No_Such_Layer, .No_Such_Frame: return fail(p, at, "no layer/frame selected")
	case .Not_Paintable: return fail(p, at, "layer '%s' is a %v layer: it can't be painted (select another with `layer NAME`)", l.name, l.kind)
	case .Background_Erase: return fail(p, at, "layer '%s' is the background: it has no transparency to erase to. Fill it with a colour instead", l.name)
	}
	n := 0
	for v in m.bits do n += int(v)
	if n == 0 do empty_region(p, at)
	else if !erase do st.report.painted[{st.layer, st.frame}] += n
	return nil
}

// A fill/erase/flip/copy whose region is empty after clipping is valid but almost always a mistake.
empty_region :: proc(p: ^Parser, at: Token) {
	w, h := p.st.spr.w, p.st.spr.h
	msg := fmt.tprintf("line %d: copy found no opaque pixels in the region, or they land outside the %dx%d canvas: nothing changed", p.line, w, h) if at.text == "copy" else fmt.tprintf("line %d: %s region is empty (outside the %dx%d canvas?): nothing changed", p.line, at.text, w, h)
	append(&p.st.report.warnings, msg)
}

put :: proc(p: ^Parser, at: Token, px: []raster.Pixel) -> Maybe(Error) {
	st := p.st
	l := st.spr.layers[st.layer]
	switch raster.put_pixels(st.spr, st.layer, st.frame, px) {
	case .None:
	case .No_Such_Layer, .No_Such_Frame: return fail(p, at, "no layer/frame selected")
	case .Not_Paintable, .Background_Erase: return fail(p, at, "layer '%s' is a %v layer: it can't be painted", l.name, l.kind)
	}
	empty := doc.transparent(st.spr)
	n := 0
	for q in px do if q.c != empty && q.x >= 0 && q.y >= 0 && q.x < st.spr.w && q.y < st.spr.h do n += 1
	if n == 0 do empty_region(p, at)
	else do st.report.painted[{st.layer, st.frame}] += n
	return nil
}

statement_grid :: proc(p: ^Parser, rows: []string, first_line: int) -> Maybe(Error) {
	st := p.st
	if !st.has_sprite do return no_sprite(p, p.toks[0])
	next(p)
	x0 := expect_int(p, "x") or_return
	y0 := expect_int(p, "y") or_return
	mirror, clear := false, false
	name := ""
	for peek(p).kind != .End {
		opt := next(p)
		switch {
		case opt.text == "mirror": mirror = true
		case opt.text == "clear": clear = true
		case opt.text == "name" && is_punct(peek(p), "="):
			next(p)
			name = expect_name(p, "a region name") or_return
		case: return fail(p, opt, "unknown grid option %s: use mirror, clear, name=NAME", describe(opt))
		}
	}
	if clear {
		everything := raster.make_mask(st.spr.w, st.spr.h)
		raster.invert(everything)
		paint(p, p.toks[0], everything, {}, erase = true) or_return
	}
	// short rows are padded with '.' to the widest row (before mirroring, so the axis stays put)
	widest := 0
	for raw in rows do widest = max(widest, len(strings.trim_space(raw)))
	keys := doc.palette_keys(st.spr)
	masks := make(map[u8]raster.Mask, context.temp_allocator)
	region := raster.make_mask(st.spr.w, st.spr.h)
	width := widest * 2 if mirror else widest
	outside := 0
	for raw, r in rows {
		row := strings.trim_space(raw)
		line := first_line + r
		col0 := strings.index(raw, row) + 1
		b := strings.builder_make(context.temp_allocator)
		strings.write_string(&b, row)
		for _ in len(row) ..< widest do strings.write_byte(&b, '.')
		if mirror do for i := widest - 1; i >= 0; i -= 1 do strings.write_byte(&b, strings.to_string(b)[i])
		row = strings.to_string(b)
		for x in 0 ..< len(row) {
			ch := row[x]
			if ch == '.' do continue
			if ch != '_' && (!doc.is_key_char(ch) || keys.index_of[ch] < 0) {
				return Error{line, col0 + (x if !mirror || x < width / 2 else width - 1 - x), fmt.tprintf("'%c' is not a palette key (use '.' to leave a pixel, '_' to erase, or bind it with `color %c #rrggbb`)", ch, ch)}
			}
			px, py := x0 + x, y0 + r
			if px < 0 || py < 0 || px >= st.spr.w || py >= st.spr.h {
				outside += 1
				continue
			}
			if ch not_in masks do masks[ch] = raster.make_mask(st.spr.w, st.spr.h)
			raster.set(masks[ch], px, py)
			if ch != '_' do raster.set(region, px, py)
		}
	}
	for ch, m in masks {
		if ch == '_' {
			paint(p, p.toks[0], m, {}, erase = true) or_return
			continue
		}
		c := resolve_color(p, Token{.Ident, string([]u8{ch}), 1}) or_return
		paint(p, p.toks[0], m, c, erase = false) or_return
	}
	if outside > 0 do append(&st.report.warnings, fmt.tprintf("line %d: %d grid pixels fall outside the %dx%d canvas", p.line, outside, st.spr.w, st.spr.h))
	if name != "" {
		key := name
		if key not_in st.regions {
			key = strings.clone(key)
			append(&st.report.regions, key)
		}
		st.regions[key] = region
	}
	return nil
}

// ---------------------------------------------------------------- regions

// expr := term (('&' | '|' | '-') term)*   left to right, no precedence
parse_expr :: proc(p: ^Parser) -> (m: raster.Mask, err: Maybe(Error)) {
	m = parse_term(p) or_return
	for {
		t := peek(p)
		if !(is_punct(t, "&") || is_punct(t, "|") || is_punct(t, "-")) do return
		if is_punct(t, "-") && peek(p, 1).kind == .Number do return // a negative number after the region: copy R -2 0
		next(p)
		rhs := parse_term(p) or_return
		switch t.text {
		case "&": raster.intersect(m, rhs)
		case "|": raster.add(m, rhs)
		case "-": raster.subtract(m, rhs)
		}
	}
}

// term := '(' expr ')' | '~' term | NAME '(' args ')' | NAME
parse_term :: proc(p: ^Parser) -> (m: raster.Mask, err: Maybe(Error)) {
	t := next(p)
	if is_punct(t, "(") {
		m = parse_expr(p) or_return
		if c := next(p); !is_punct(c, ")") do return m, fail(p, c, "expected ')', got %s", describe(c))
		return
	}
	if is_punct(t, "~") {
		m = parse_term(p) or_return
		raster.invert(m)
		return
	}
	if t.kind != .Ident do return m, fail(p, t, "expected a region or shape, got %s", describe(t))
	if is_punct(peek(p), "(") do return call(p, t)
	return region(p, t)
}

region :: proc(p: ^Parser, t: Token) -> (m: raster.Mask, err: Maybe(Error)) {
	r, ok := p.st.regions[t.text]
	if !ok {
		names := make([dynamic]string, context.temp_allocator)
		for k in p.st.regions do append(&names, k)
		hint := did_you_mean(t.text, names[:])
		if hint == "" && slice_has(SHAPES, t.text) do hint = fmt.tprintf(" (%s is a shape: write %s(...))", t.text, t.text)
		if hint == "" do hint = " (regions only live within one script for now: define it in this script)"
		return m, fail(p, t, "unknown region '%s'%s", t.text, hint)
	}
	m = raster.make_mask(r.w, r.h)
	copy(m.bits, r.bits)
	return
}

slice_has :: proc(s: []string, v: string) -> bool {
	for x in s do if x == v do return true
	return false
}

Arg :: struct {
	tok:  Token,
	num:  int,
	is_num: bool,
	word: string, // bare identifier, string or key character
	mask: raster.Mask,
	is_mask: bool,
}

call :: proc(p: ^Parser, name: Token) -> (m: raster.Mask, err: Maybe(Error)) {
	next(p) // (
	args := make([dynamic]Arg, context.temp_allocator)
	for !is_punct(peek(p), ")") {
		if len(args) > 0 {
			if c := next(p); !is_punct(c, ",") do return m, fail(p, c, "expected ',' or ')', got %s", describe(c))
		}
		t := peek(p)
		a := Arg{tok = t}
		switch {
		case t.kind == .Number || (is_punct(t, "-") && peek(p, 1).kind == .Number):
			start := p.pos
			a.num = parse_arith(p) or_return
			a.is_num = true
			if p.pos == start + 1 && len(t.text) == 1 do a.word = t.text // `color(1)`: a key
		case (t.kind == .Ident || t.kind == .String || t.kind == .Punct || t.kind == .Hex) && (is_punct(peek(p, 1), ",") || is_punct(peek(p, 1), ")")) && !is_punct(t, "("):
			next(p)
			a.word = t.text
		case t.kind == .End:
			return m, fail(p, t, "missing ')'")
		case:
			a.mask = parse_expr(p) or_return
			a.is_mask = true
		}
		append(&args, a)
	}
	next(p) // )
	return shape(p, name, args[:])
}

shape :: proc(p: ^Parser, name: Token, args: []Arg) -> (m: raster.Mask, err: Maybe(Error)) {
	st := p.st
	w, h := st.spr.w, st.spr.h
	m = raster.make_mask(w, h)

	nums :: proc(p: ^Parser, name: Token, args: []Arg, n: int, sig: string) -> (v: [8]int, err: Maybe(Error)) {
		if len(args) < n do return v, fail(p, name, "%s needs %d numbers: %s", name.text, n, sig)
		for i in 0 ..< n {
			if !args[i].is_num do return v, fail(p, args[i].tok, "%s: argument %d must be a number (%s)", name.text, i + 1, sig)
			v[i] = args[i].num
		}
		return
	}
	flag :: proc(args: []Arg, at: int, word: string) -> bool {
		return len(args) > at && args[at].word == word
	}
	mask_arg :: proc(p: ^Parser, name: Token, args: []Arg, i: int) -> (raster.Mask, Maybe(Error)) {
		if i >= len(args) do return {}, fail(p, name, "%s needs a region", name.text)
		a := args[i]
		if a.is_mask do return a.mask, nil
		if a.word != "" do return region(p, a.tok)
		return {}, fail(p, a.tok, "%s: expected a region", name.text)
	}
	dir_arg :: proc(p: ^Parser, name: Token, args: []Arg, i: int) -> (string, Maybe(Error)) {
		if i >= len(args) || !slice_has(DIRS, args[i].word) {
			at := args[i].tok if i < len(args) else name
			return "", fail(p, at, "%s: direction must be one of %v", name.text, DIRS)
		}
		return args[i].word, nil
	}
	too_many :: proc(p: ^Parser, name: Token, args: []Arg, max_n: int) -> Maybe(Error) {
		if len(args) > max_n do return fail(p, args[max_n].tok, "%s takes at most %d arguments", name.text, max_n)
		return nil
	}

	switch name.text {
	case "rect", "ellipse":
		sig := "(x, y, w, h[, hollow])"
		v := nums(p, name, args, 4, sig) or_return
		too_many(p, name, args, 5) or_return
		if len(args) == 5 && !flag(args, 4, "hollow") do return m, fail(p, args[4].tok, "%s: the 5th argument can only be `hollow`", name.text)
		filled := !flag(args, 4, "hollow")
		if v[2] < 0 || v[3] < 0 do return m, fail(p, name, "%s: width and height can't be negative, got %d x %d", name.text, v[2], v[3])
		if name.text == "rect" do raster.rect(m, v[0], v[1], v[2], v[3], filled)
		else do raster.ellipse(m, v[0], v[1], v[2], v[3], filled)
	case "circle":
		v := nums(p, name, args, 3, "(cx, cy, r[, hollow])") or_return
		too_many(p, name, args, 4) or_return
		if v[2] < 0 do return m, fail(p, name, "circle: radius can't be negative, got %d", v[2])
		raster.circle(m, v[0], v[1], v[2], !flag(args, 3, "hollow"))
	case "line", "poly":
		min_pts := 2 if name.text == "line" else 3
		thin := name.text == "line" && len(args) > 0 && args[len(args) - 1].word == "thin"
		args := args[:len(args) - 1] if thin else args
		if len(args) < min_pts * 2 || len(args) % 2 != 0 do return m, fail(p, name, "%s needs an even list of x, y numbers (at least %d points)", name.text, min_pts)
		pts := make([][2]int, len(args) / 2, context.temp_allocator)
		for &pt, i in pts {
			for j in 0 ..< 2 do if !args[i * 2 + j].is_num do return m, fail(p, args[i * 2 + j].tok, "%s: expected a number", name.text)
			pt = {args[i * 2].num, args[i * 2 + 1].num}
		}
		if name.text == "poly" do raster.polygon(m, pts)
		else do for i in 0 ..< len(pts) - 1 do raster.line(m, pts[i].x, pts[i].y, pts[i + 1].x, pts[i + 1].y)
		if thin do raster.thin(m)
	case "flood":
		v := nums(p, name, args, 2, "(x, y)") or_return
		too_many(p, name, args, 2) or_return
		m = raster.flood_layer(st.spr, st.layer, st.frame, v[0], v[1])
	case "color":
		if len(args) != 1 do return m, fail(p, name, "color needs one key or #hex: color(g)")
		t := args[0].tok
		if args[0].is_num do t = Token{.Number, args[0].word, t.col}
		c := resolve_color(p, t) or_return
		for y in 0 ..< h do for x in 0 ..< w do if doc.pixel_at(st.spr, st.layer, st.frame, x, y) == c do raster.set(m, x, y)
	case "layer":
		if len(args) != 1 || args[0].word == "" do return m, fail(p, name, "layer needs a layer name: layer(body)")
		li, ok := doc.find_layer(st.spr, args[0].word)
		if !ok do return m, fail(p, args[0].tok, "no layer '%s'", args[0].word)
		empty := doc.transparent(st.spr)
		bg := doc.is_background(st.spr.layers[li])
		for y in 0 ..< h do for x in 0 ..< w {
			px := doc.pixel_at(st.spr, li, st.frame, x, y)
			if bg || (px != empty && !(st.spr.mode != .Indexed && doc.to_rgba(st.spr, px)[3] == 0)) do raster.set(m, x, y)
		}
	case "all":
		too_many(p, name, args, 0) or_return
		raster.invert(m)
	case "outline":
		src := mask_arg(p, name, args, 0) or_return
		too_many(p, name, args, 2) or_return
		if len(args) == 2 && !flag(args, 1, "corners") && !flag(args, 1, "thin") do return m, fail(p, args[1].tok, "outline: the 2nd argument is corners or thin")
		m = raster.outline(src, corners = flag(args, 1, "corners"))
		if flag(args, 1, "thin") do raster.thin(m)
	case "thin":
		// the region minus the corners of its L-shaped doubles: erase color(k) - thin(color(k))
		src := mask_arg(p, name, args, 0) or_return
		too_many(p, name, args, 1) or_return
		m = src
		raster.thin(m)
	case "edge":
		src := mask_arg(p, name, args, 0) or_return
		too_many(p, name, args, 1) or_return
		m = raster.edge(src)
	case "side":
		src := mask_arg(p, name, args, 0) or_return
		dir := dir_arg(p, name, args, 1) or_return
		bx, by, bw, bh, any := raster.bbox(src)
		if !any do return
		for y in 0 ..< h do for x in 0 ..< w {
			if !raster.get(src, x, y) do continue
			keep := true
			if strings.contains(dir, "left") do keep &&= x < bx + (bw + 1) / 2
			if strings.contains(dir, "right") do keep &&= x >= bx + bw / 2
			if strings.contains(dir, "top") do keep &&= y < by + (bh + 1) / 2
			if strings.contains(dir, "bottom") do keep &&= y >= by + bh / 2
			if keep do raster.set(m, x, y)
		}
	case "rim":
		// pixels of the region whose neighbour toward `dir` is outside it: the lit (or shadowed) edge
		src := mask_arg(p, name, args, 0) or_return
		dir := dir_arg(p, name, args, 1) or_return
		for y in 0 ..< h do for x in 0 ..< w {
			if !raster.get(src, x, y) do continue
			hit := false
			if strings.contains(dir, "left") do hit ||= !raster.get(src, x - 1, y)
			if strings.contains(dir, "right") do hit ||= !raster.get(src, x + 1, y)
			if strings.contains(dir, "top") do hit ||= !raster.get(src, x, y - 1)
			if strings.contains(dir, "bottom") do hit ||= !raster.get(src, x, y + 1)
			if hit do raster.set(m, x, y)
		}
	case "checker":
		src := mask_arg(p, name, args, 0) or_return
		too_many(p, name, args, 2) or_return
		m = src
		raster.checker(m, odd = flag(args, 1, "odd"))
	case "bayer":
		src := mask_arg(p, name, args, 0) or_return
		if len(args) != 2 || !args[1].is_num || args[1].num < 0 || args[1].num > 16 do return m, fail(p, name, "bayer needs (region, level) with level 0..16 (8 = 50%%)")
		m = src
		raster.bayer(m, args[1].num)
	case "text":
		if len(args) != 3 || !args[0].is_num || !args[1].is_num || args[2].word == "" do return m, fail(p, name, "text needs (x, y, \"TEXT\"): a 3x5 font, 4 px per character")
		for ch, i in transmute([]u8)args[2].word {
			rows, ok := glyph(ch)
			if !ok do return m, fail(p, args[2].tok, "text: no glyph for '%c' (letters, digits and .,!?:-+/'() )", ch)
			for r in 0 ..< 5 do for c in 0 ..< 3 do if rows[r][c] == '#' do raster.set(m, args[0].num + i * 4 + c, args[1].num + r)
		}
	case "shift":
		src := mask_arg(p, name, args, 0) or_return
		if len(args) != 3 || !args[1].is_num || !args[2].is_num do return m, fail(p, name, "shift needs (region, dx, dy)")
		dx, dy := args[1].num, args[2].num
		for y in 0 ..< h do for x in 0 ..< w do if raster.get(src, x, y) do raster.set(m, x + dx, y + dy)
	case:
		return m, fail(p, name, "unknown shape '%s'%s", name.text, did_you_mean(name.text, SHAPES))
	}
	return
}

// ---------------------------------------------------------------- blend names

BLEND_NAMES :: []string {
	"normal", "multiply", "screen", "overlay", "darken", "lighten", "color_dodge", "color_burn",
	"hard_light", "soft_light", "difference", "exclusion", "hue", "saturation", "color", "luminosity",
	"addition", "subtract", "divide",
}

blend_by_name :: proc(s: string) -> (view.Blend, bool) {
	for n, i in BLEND_NAMES do if n == s do return view.Blend(i), true
	return .Normal, false
}

// "OK 3 statements; body f0: 120 px; shade f0: 12 px erased", layers and frames in order.
summary :: proc(spr: ^doc.Sprite, r: ^Report, allocator := context.temp_allocator) -> string {
	b := strings.builder_make(allocator)
	fmt.sbprintf(&b, "OK %d statement%s", r.statements, "" if r.statements == 1 else "s")
	keys := make([dynamic][2]int, context.temp_allocator)
	for k in r.painted do append(&keys, k)
	for k in r.erased do if k not_in r.painted do append(&keys, k)
	slice.sort_by(keys[:], proc(a, b: [2]int) -> bool {return a[0] < b[0] || (a[0] == b[0] && a[1] < b[1])})
	for k in keys {
		fmt.sbprintf(&b, "; %s f%d:", spr.layers[k[0]].name, k[1])
		if n, ok := r.painted[k]; ok do fmt.sbprintf(&b, " %d px", n)
		if n, ok := r.erased[k]; ok do fmt.sbprintf(&b, "%s %d px erased", "" if k not_in r.painted else ",", n)
	}
	return strings.to_string(b)
}

layer_has_cels :: proc(spr: ^doc.Sprite, layer: int) -> bool {
	for fr in spr.frames do for c in fr.cels do if c.layer == layer do return true
	return false
}

// Add the number of non-transparent layer pixels inside `m` to counts[(layer, frame)].
count_opaque_in :: proc(spr: ^doc.Sprite, layer, frame: int, m: raster.Mask, counts: ^map[[2]int]int) {
	empty := doc.transparent(spr)
	n := 0
	for y in 0 ..< m.h do for x in 0 ..< m.w {
		if !m.bits[y * m.w + x] do continue
		c := doc.pixel_at(spr, layer, frame, x, y)
		if c != empty && !(spr.mode != .Indexed && doc.to_rgba(spr, c)[3] == 0) do n += 1
	}
	if n > 0 do counts[{layer, frame}] += n
}

// Keep named regions on the art after `offset`/`canvas`: shift them, and resize to the canvas.
shift_regions :: proc(st: ^State, dx, dy, w, h: int) {
	for _, &m in st.regions {
		out := raster.make_mask(w, h)
		for y in 0 ..< m.h do for x in 0 ..< m.w do if m.bits[y * m.w + x] do raster.set(out, x + dx, y + dy)
		m = out
	}
}

// FROM:TO key pairs separated by commas: l:b,h:B
parse_remap :: proc(p: ^Parser) -> (pairs: map[doc.Color]doc.Color, err: Maybe(Error)) {
	pairs = make(map[doc.Color]doc.Color, context.temp_allocator)
	for {
		from := resolve_color(p, next(p)) or_return
		if c := next(p); !is_punct(c, ":") do return pairs, fail(p, c, "remap pairs are FROM:TO keys, e.g. l:b,h:B")
		to := resolve_color(p, next(p)) or_return
		pairs[from] = to
		if !is_punct(peek(p), ",") do return
		next(p)
	}
}

opaque_px :: proc(spr: ^doc.Sprite, c: doc.Color) -> bool {
	return c != doc.transparent(spr) && !(spr.mode != .Indexed && doc.to_rgba(spr, c)[3] == 0)
}

// rotate R 90|180|270 (clockwise) and scale R K: move a region's opaque pixels.
// The region's pixels are cleared first; rotation keeps the bounding box centre,
// scaling grows from its top-left corner.
transform_region :: proc(p: ^Parser, head: Token, m: raster.Mask, deg, k: int) -> Maybe(Error) {
	st := p.st
	bx, by, bw, bh, any := raster.bbox(m)
	if !any {
		empty_region(p, head)
		return nil
	}
	empty := doc.transparent(st.spr)
	px := make([dynamic]raster.Pixel, context.temp_allocator)
	src := make([dynamic]raster.Pixel, context.temp_allocator)
	for y in by ..< by + bh do for x in bx ..< bx + bw {
		if !raster.get(m, x, y) do continue
		append(&px, raster.Pixel{x, y, empty})
		if c := doc.pixel_at(st.spr, st.layer, st.frame, x, y); opaque_px(st.spr, c) do append(&src, raster.Pixel{x, y, c})
	}
	nw, nh := bw, bh
	if deg == 90 || deg == 270 do nw, nh = bh, bw
	nbx, nby := bx + (bw - nw) / 2, by + (bh - nh) / 2
	for s in src {
		lx, ly := s.x - bx, s.y - by
		if k > 1 {
			for dy in 0 ..< k do for dx in 0 ..< k do append(&px, raster.Pixel{bx + lx * k + dx, by + ly * k + dy, s.c})
			continue
		}
		tx, ty := lx, ly
		switch deg {
		case 90: tx, ty = bh - 1 - ly, lx
		case 180: tx, ty = bw - 1 - lx, bh - 1 - ly
		case 270: tx, ty = ly, bw - 1 - lx
		}
		append(&px, raster.Pixel{nbx + tx, nby + ty, s.c})
	}
	return put(p, head, px[:])
}
