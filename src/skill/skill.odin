// The pixel-art skill, embedded at build time so every agent gets it with the binary:
// Claude Code loads skills/pixel-art as a plugin skill; other agents read the same text
// through `pxl skill` or the MCP resources pxl://skill/<name>.
package skill

Doc :: struct {
	name:  string,
	about: string,
	text:  string,
}

DOCS := [?]Doc {
	{"SKILL", "how to draw with pxl: the loop, writing to the right pixels", #load("../../skills/pixel-art/SKILL.md", string)},
	{"pxl-recipes", "executable pxl patterns: shading, outlines, animation, tile previews", #load("../../skills/pixel-art/reference/pxl-recipes.md", string)},
	{"craft", "clusters, lines and curves, banding, pillow shading, outlines, dithering", #load("../../skills/pixel-art/reference/craft.md", string)},
	{"color", "palette budgets, hue-shifted ramps, value checks", #load("../../skills/pixel-art/reference/color.md", string)},
	{"characters", "proportions by size, faces and eyes, facing", #load("../../skills/pixel-art/reference/characters.md", string)},
	{"animation", "frame counts and timing, key poses, ripples, boiling", #load("../../skills/pixel-art/reference/animation.md", string)},
	{"tiles", "seamless tiles and autotile sets", #load("../../skills/pixel-art/reference/tiles.md", string)},
	{"review", "diagnosing a finished sprite or animation", #load("../../skills/pixel-art/reference/review.md", string)},
}

find :: proc(name: string) -> (Doc, bool) {
	for d in DOCS do if d.name == name do return d, true
	return {}, false
}
