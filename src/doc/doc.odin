// The sprite model. Mirrors Aseprite's so .aseprite files round-trip.
// Imports nothing of ours: every other package depends on this one.
package doc

Color_Mode :: enum u16 {
	Indexed   = 8,
	Grayscale = 16,
	RGBA      = 32,
}

bytes_per_pixel :: proc(m: Color_Mode) -> int {
	return int(m) / 8
}

// pixels: w*h*bytes_per_pixel. Indexed = index, Grayscale = value+alpha, RGBA = r,g,b,a.
Image :: struct {
	w, h:   int,
	pixels: []u8,
}

Layer_Kind :: enum u16 {
	Normal  = 0,
	Group   = 1,
	Tilemap = 2,
}

// Layer flags as stored in the file.
LAYER_VISIBLE    :: 1
LAYER_EDITABLE   :: 2
LAYER_BACKGROUND :: 8
LAYER_REFERENCE  :: 64

Layer :: struct {
	name:        string,
	kind:        Layer_Kind,
	flags:       u16,
	child_level: u16, // nesting depth under groups
	blend:       u16, // 0 normal, 1 multiply, 2 screen ... (Aseprite order)
	opacity:     u8,
	tileset:     u32, // Tilemap only
	uuid:        [16]u8, // only stored when Sprite.flags has FLAG_LAYER_UUID
	user_data:   []u8, // raw User Data chunk body, nil if none
}

Cel_Kind :: enum u8 {
	Image, // pixels in `image` (stored raw or compressed in the file)
	Linked, // shares the cel of frame `link`
	Tilemap,
}

Cel :: struct {
	layer:     int,
	x, y:      int,
	opacity:   u8,
	z_index:   i16,
	kind:      Cel_Kind,
	image:     Image,
	link:      int, // Linked: frame whose cel this one shares
	tilemap:   []u8, // Tilemap: opaque cel body, written back unchanged
	extra:     []u8, // raw Cel Extra chunk body, nil if none
	user_data: []u8,
}

// A chunk pxl doesn't model (slices, tilesets, color profile, ...),
// kept byte for byte together with the user data chunks that followed it.
Raw_Chunk :: struct {
	type:      u16,
	data:      []u8,
	user_data: [dynamic][]u8,
}

Frame :: struct {
	duration: u16, // ms
	cels:     [dynamic]Cel,
	raw:      [dynamic]Raw_Chunk,
}

Tag_Dir :: enum u8 {
	Forward          = 0,
	Reverse          = 1,
	Ping_Pong        = 2,
	Ping_Pong_Reverse = 3,
}

Tag :: struct {
	name:      string,
	from, to:  u16,
	dir:       Tag_Dir,
	repeat:    u16, // 0 = forever
	color:     [3]u8, // deprecated; real colour lives in user_data
	user_data: []u8,
}

Palette_Entry :: struct {
	rgba:     [4]u8,
	has_name: bool,
	name:     string,
}

FLAG_LAYER_OPACITY_VALID :: 1
FLAG_LAYER_UUID          :: 4

Sprite :: struct {
	w, h:              int,
	mode:              Color_Mode,
	flags:             u32,
	speed:             u16, // deprecated header field, kept as-is
	transparent_index: u8,
	ncolors:           u16,
	pixel_w, pixel_h:  u8,
	grid_x, grid_y:    i16,
	grid_w, grid_h:    u16,
	palette:           [dynamic]Palette_Entry,
	user_data:         []u8, // sprite-level user data
	layers:            [dynamic]Layer,
	frames:            [dynamic]Frame,
	tags:              [dynamic]Tag,
}
