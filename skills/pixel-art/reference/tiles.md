# Tiles

## Size

16x16 is the most common tile; 8x8 works; beyond 32x32 is rarely worth it.
Top-down characters are commonly 1x2 tiles (16x32).

## Seamless tiles

- Let clusters cross the tile edges and wrap around to the opposite side.
- Spread visual weight evenly so no spot dominates; a bright or dark spot repeated every
  16 px is the grid showing through.
- Key clusters may touch corner to corner but not edge to edge.
- Keep texture contrast low; never put two busy textures side by side; leave quiet areas.
- Variants: a row of identical tiles needs at least one variant (busy and quiet versions
  that "look different but the same"). Mirroring makes variants only if the light allows it.

Continue clusters across column W-1 to column 0 and row H-1 to row 0. Render the [3×3 preview](pxl-recipes.md#preview-a-repeating-tile) and inspect both joins, including the point where four tiles meet.

## Autotiles

| Scheme | Tiles | Handles |
|---|---|---|
| Corner (marching squares) | 16 | each corner solid or empty; few tiles, shapes get repetitive |
| Edge mask (N/E/S/W) | 16 | |
| Blob | 47 (+ empty) | all 8 neighbours; walls, cliffs, rivers, 1-tile paths |
| Sub-blob (RPG Maker A2 style) | 20 quarter-tiles | assembled from 4 quadrants |

Most blob tiles are built from a few pieces: an outer corner, an inner corner, a straight edge
and a fill. Draw those first and assemble the rest.

Use pxl to draw and export the tile artwork. For an autotile set, use the target engine's mask ordering and test representative inside and outside corners in that engine.

## Views

- Side view: ground tiles have a lit top edge (grass lip, highlight) and darker body.
- Top-down: walls show their front face; the top face is lighter.
- Isometric uses 2:1 lines (not true 30°, which makes uneven 2,3,2,3 steps).
