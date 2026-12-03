# Craft fundamentals

This guide draws on tutorials by Derek Yu, Pixel Joint's cure, saint11, Slynyrd, Arne
Jansson, and Lospec contributors. In the examples, `.` is transparent, `O` is outline,
and `d m l h` mark dark, mid, light, and highlight tones.

## What gives generated pixel art away

Players and artists name a short list of faults (blogs and forums, Dec 2026). Some can't happen in pxl; the rest are choices.

| Fault | In pxl |
|---|---|
| Mixed pixel sizes ("mixels"), blur, half-pixel edges, off-grid layout | impossible: one grid, palette keys, integer `--scale` |
| Pillow shading, banding, jaggies, doubles, orphan pixels, noise, too many colours, light from several sides | possible: the sections below |

The same faults are common in beginners' work, so fixing them is craft, not disguise.

## Readability

- The subject must read at 1x in under a second. Test: imagine every non-`.` pixel in one
  colour. Limbs must not merge into the torso, props must not merge into the body.
- Proportion errors change what the object is (a short blade reads as a spear tip).
  Exaggerate the parts that carry the idea; drop the ones that can't fit.
- Separate parts by hue or value at their boundary (shirt vs trousers, hair vs face).

## Clusters

- A cluster is a group of same-colour pixels touching edge to edge. Use few, large clusters;
  shape them against each other like puzzle pieces.
- An orphan (a pixel with no same-colour neighbour) is noise unless it is a deliberate eye,
  glint or tiny detail. Delete it, merge it, or grow it into a cluster.

```
BAD: speckle      GOOD: clusters
mmmmmmmm          mmmmmmmm
mmlmmmdm          mmllmmmm
mmmmlmmm          mlllmmmm
mdmmmmlm          mmlmmmdm
mmmmdmmm          mmmmmddm
```

## Lines and curves

- A straight line repeats one run length: 1:1, 2:1, 1:2, 3:1... An in-between angle alternates
  regularly (2,1,2,1). A stray step (3,1,2,2) is a jaggy.
- A curve changes run length monotonically: long runs at the top/bottom/sides of a circle,
  short runs at the diagonals. 4,2,1,1 is round; 4,1,2,1 is a lump.
- A 1-px line has no L-shaped triples (doubles) except at an intended corner.
- Boundaries between shades follow the same rules.
- Generated lines (and ellipses) leave short end segments: read the runs back and hand-fix.

```
2:1 good       2:1 jaggy       double         clean
XX......       XXX.....        X...           X...
..XX....       ...X....        XX..           .X..
....XX..       ....XX..        .XX.           ..X.
......XX       ......XX        ..X.           ...X
```

## Light and shading

- Decide the light once (default: top left, slightly in front) and shade every form from it.
- **Pillow shading** (rings getting darker toward the outline, no light direction) is the most
  common generated-art tell. Darken only the faces turned away from the light.

```
PILLOW (bad)      LIT FROM TOP-LEFT
.dddddd.          .llllmm.
ddmmmmdd          llhllmmd
dmmllmmd          llllmmdd
dmmllmmd          lllmmmdd
ddmmmmdd          mmmmmddd
.dddddd.          .mmdddd.
```

- Flat faces take one colour; round forms take a ramp along the curvature.
- Build a shadow from the solid silhouette, not from one colour's region: holes in the region
  (eyes, ear insides) cast their own small shadows and the form turns mottled.
- Cast shadows are sharp; form shadows are softer.
- Highlights are small and only on glossy materials. Not everything gets a highlight.
- Optional: a bounce light (slightly lighter spot inside the shadow), a rim light from behind.

## Banding

Bands of shades that run parallel to the outline (hugging) or end on the same row/column
(staircase) reveal the grid. Stagger band ends, vary band widths, end a gradient against
another one at a natural edge.

```
BANDED            BROKEN UP
44444444          33344444
33333333          33334443
22222222          33332222
11111111          22221111
```

## Anti-aliasing

- Only on steps of 2+ pixels, only inside the sprite (never on the outer edge of a sprite that
  sits on unknown backgrounds), and at most half the step length.
- Too much AA reads as blur. When unsure, skip it.

## Outlines

- Dark coloured outline (not pure black) is the readable default for game sprites.
- Selective outline (selout): lighter outline on the lit side, darker on the shadow side;
  gives softness at 32 px+.
- Remove internal outline pixels where parts touch, or the sprite reads as cut-out pieces.
- Centre symmetric parts on the same column. A circle of radius r is 2r+1 px wide (odd); a neck
  or cap on it must be odd-width with the same centre, or its outline doubles on one shoulder.
- No outline: works for large, high-contrast forms; risky on busy backgrounds.

## Dithering

Use it for large flat areas (skies) and short transitions between two ramp steps, or for
rough textures. Never as a substitute for a colour, never noise dither, never on tiny sprites.

## Details

Last, and fewer than you think. A detail that becomes 1–2 stray pixels at 1x is noise.
