package doc

// One character per palette entry, shared by the text grid (`look`) and the
// drawing language, so what an agent reads is what it can write back.
// '.' (transparent / leave), '_' (erase) and the language's operators are never keys.
@(rodata) KEYS := "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ!$%*+?@^:;<>"

Keys :: struct {
	index_of: [256]int, // key char -> palette index, -1 if unused
	key_of:   map[int]u8, // palette index -> key char
}

is_key_char :: proc(c: u8) -> bool {
	for k in transmute([]u8)KEYS do if k == c do return true
	return false
}

// A palette entry whose name is one key character (set with `color k #hex`,
// saved in the .aseprite file) gets that key. Every other entry i gets KEYS[i]
// if nobody claimed it. Indexed sprites' transparent entry gets none.
palette_keys :: proc(spr: ^Sprite, allocator := context.temp_allocator) -> (k: Keys) {
	for &v in k.index_of do v = -1
	k.key_of = make(map[int]u8, allocator)
	skip := int(spr.transparent_index) if spr.mode == .Indexed else -1
	for e, i in spr.palette {
		if i == skip || !e.has_name || len(e.name) != 1 do continue
		c := e.name[0]
		if is_key_char(c) && k.index_of[c] < 0 {
			k.index_of[c] = i
			k.key_of[i] = c
		}
	}
	for i in 0 ..< min(len(spr.palette), len(KEYS)) {
		if i == skip || i in k.key_of do continue
		c := KEYS[i]
		if k.index_of[c] < 0 {
			k.index_of[c] = i
			k.key_of[i] = c
		}
	}
	return
}
