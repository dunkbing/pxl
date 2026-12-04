---
name: pixel-art
description: Draw, edit, animate, or review pixel-art sprites and tiles with pxl. Use for palette-based pixel work and editable .aseprite files, sprite sheets, or animated GIFs.
---

# Pixel art with pxl

Use the user's canvas, palette, view, and asset conventions. For an existing sprite, inspect the composite and target layer at the intended frame before editing. For a new sprite, choose its footprint, light direction, and the feature that must read at native size. A 16–32 px canvas is a useful starting point for a small asset when the user leaves size open.

## Draw, inspect, refine

1. Block the silhouette in one color. Use grids for distinctive contours and geometry for regular parts. Check the silhouette at 1× before shading. Give a key prop or gesture its own space and leave room for the outline and motion.
2. Separate materials with flat color clusters. Shade from the chosen light with a few distinct values. Use a shifted mask as a starting point for round forms, then clean up bands or awkward edges in a small grid patch.
3. Add details that survive at 1×. After each meaningful batch, read back the affected area and check the frame, layer, position, and shape. A paint count confirms activity, while the grid shows where it landed.
4. Inspect the image at 1× for readability and at integer zoom for stray pixels, jaggies, and cluster edges. For animation, compare key poses in a strip and watch the exported loop if playback is available. For tiles, judge seams and repeated landmarks in a 3×3 preview.

## Write to the intended pixels

- Use the pxl MCP tools when connected, or run `pxl spec` for the CLI language reference. A new file starts with `sprite W H`. With the CLI, run `pxl eval art.aseprite script.pxl --look` to apply a script and see the result. With MCP, use `eval` with `file` and `code`; it normally returns a composite grid for sprites up to 64×64; pass `bare: true` to drop the rulers and legend (about 30% fewer tokens) once you know the keys. Use `look` in PNG mode for larger sprites, and `scale: 1` to see the true 1× size (PNG mode otherwise fits about 256 px).
- Before patching, select the frame and layer explicitly in the script. Inspect that layer with `look` (CLI `pxl look art.aseprite --frame N --layer NAME`). The composite may contain colors from other layers or temporary keys marked `(not in palette)`. Write only real palette keys from the current legend.
- Write a small rectangle with `grid X Y … end`. Use equal-width rows, ASCII palette keys, `.` to leave pixels untouched, and `_` to erase. Strip rulers and row numbers. `mirror` doubles the written width, including the center pair.
- Named regions are canvas-coordinate masks. Rebuild or shift them after moving the artwork. They persist across MCP calls for the same file and must be defined again in each CLI run. Reinspect the sprite after an external edit or a snapshot restore and refresh any regions you plan to reuse.
- CLI views: `pxl look art.aseprite --layer NAME --crop x,y,w,h` prints that rectangle as a paste-ready `grid X Y … end` block (MCP: `look` with `crop`). `pxl png art.aseprite out.png --strip` shows every frame in a row; `--onion --frame N` tints the pixels that differ in the previous (red) and next (green) frame. `pxl eval art.aseprite script.pxl --new` reruns a whole script that starts with `sprite` over an existing file (MCP: `new: true`).
- A new sprite has an empty palette (add `pico8` for the PICO-8 keys); the first `layer NAME` names its default layer. Quote layer names with spaces: `layer "Layer 1"`. Rebinding a key warns, because pixels already drawn keep the old colour.
- For a deliverable, keep one script that rebuilds the whole sprite and rerun it with `--new` (MCP: `new: true`); `def`, `let` and `for` keep a multi-frame script short (see the walk in pxl recipes). A plain `eval` keeps the previous file as `<file>.bak`; `--new` does not.
- Every `eval` ends with `check:` lines when it finds something: lone pixels, more colours than the sprite size needs, near-duplicate colours, a layer that changes by only a few pixels between frames (shimmer), and frames whose lowest row differs (feet off the ground). Treat them as leads, not errors: keep a deliberate eye or glint, fix the rest. `pxl lint FILE` runs the same checks; `--no-check` (MCP `check: false`) turns them off.
- `palette sweetie16` (also pico8, db16, endesga32, gameboy) binds keys 1..9, a.. to a tested palette; pick 3–4 entries per material rather than using them all. `remap a:b,c:d` recolours the current layer and frame (`everywhere` for the whole sprite), e.g. for an enemy variant.
- A script error reports its location and rolls back the batch. Fix the error and rerun it. For a substantial existing-sprite edit, use a scratch copy or an MCP snapshot so the earlier version is easy to recover.

Deliver the editable sprite and requested exports when creating or editing artwork. For a review request, report findings with the affected frames, layers, or coordinates. Report the checks you actually performed and any remaining visual issue that affects use.

## References

- [pxl recipes](reference/pxl-recipes.md) for an executable lantern, localized edits, and tile previews.
- [Craft](reference/craft.md) and [color](reference/color.md) for cluster shapes, edges, lighting, and palette decisions.
- [Characters](reference/characters.md) for figures, proportions, and facing.
- [Animation](reference/animation.md) for poses, timing, and stable pixels.
- [Tiles](reference/tiles.md) for repeating textures and autotile layouts.
- [Review](reference/review.md) for diagnosing a finished sprite or animation.
