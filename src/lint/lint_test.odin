// odin test src/lint
package lint

import "core:strings"
import "core:testing"
import vmem "core:mem/virtual"
import "../doc"
import "../raster"

@(test)
finds_what_agents_miss :: proc(t: ^testing.T) {
	arena: vmem.Arena
	context.allocator = vmem.arena_allocator(&arena)
	defer vmem.arena_destroy(&arena)

	spr := doc.new_sprite(8, 8, .Indexed)
	m := raster.make_mask(8, 8)
	raster.rect(m, 1, 1, 3, 3)
	raster.paint(&spr, 0, 0, m, {5, 0, 0, 0})
	dot := raster.make_mask(8, 8)
	raster.set(dot, 6, 6)
	raster.paint(&spr, 0, 0, dot, {9, 0, 0, 0}) // a lone pixel
	testing.expect_value(t, len(check(&spr)), 1)
	testing.expect(t, strings.contains(check(&spr)[0], "(6,6)"))

	// a second frame where the block lifts off the ground (and the dot is gone)
	append(&spr.frames, doc.Frame{duration = 100})
	m2 := raster.make_mask(8, 8)
	raster.rect(m2, 1, 0, 3, 3)
	raster.paint(&spr, 0, 1, m2, {5, 0, 0, 0})
	found := strings.join(check(&spr)[:], "\n")
	testing.expectf(t, strings.contains(found, "lowest row per frame [6, 2]"), "%s", found)

	clean := doc.new_sprite(8, 8, .Indexed)
	raster.paint(&clean, 0, 0, m, {5, 0, 0, 0})
	testing.expect_value(t, report(&clean), "")
}
