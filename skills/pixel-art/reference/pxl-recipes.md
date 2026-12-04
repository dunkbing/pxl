# pxl recipes

## Lantern silhouette and materials

Run this script against a new file. Inspect the `lantern` layer at frame 0 before drawing the flame. The outside curve is drawn by hand, and the glass and metal use separate color clusters.

```pxl
sprite 16 16 indexed
color k #241b32
color m #68465d
color h #d68b56
color g #342b47
color b #51405e
color a #ec694c
color y #ffb456
color w #fff2ac
layer lantern
grid 2 1
.....kk.....
....khmk....
....k..k....
...kkmmkk...
..khhhhhmk..
.kmkkkkkkmk.
.khgbbbbgmk.
.khgbggggmk.
.kmgbggggmk.
.kmggggggmk.
.kmggggggmk.
.kmkkkkkkmk.
..khhhhmmk..
...kkkkkk...
end
```

For regular round forms on another sprite, try a base fill, a shadow away from the light, and a small highlight. Replace the sample palette keys if they are in use. Reserve room around the form for the outline.

```pxl
ramp pqr #5577a8
body = ellipse(3, 4, 10, 8)
fill body q
fill body - shift(body, -2, -1) p
fill rim(body, top_left) & rect(4, 4, 4, 3) r
fill outline(body) k
```

On a large flat form, a full `rim(R, top_left)` draws an even light border that reads as banding. Limit it to the part that faces the light (the `& rect(...)` above), or patch the lit edge by hand with a small grid so its width varies.

Use parentheses for mixed selectors. They otherwise evaluate left to right. `outline(R)` paints outside the mask, `outline(R, corners)` includes diagonals, and `edge(R)` stays inside. If parts should share an outline, outline their union. Use ordered dither such as `bayer(R, 8)` only where a short transition reads well in the rendered image.

## Add a moving part

Apply this as a second script to the lantern. It keeps the shell fixed by copying frame 0 and changing only the flame layer. The cold glass and warm flame remain distinct even at 1×.

```pxl
frame 0 dur=250
layer flame
grid 6 8
..a.
.ay.
aywa
.aa.
end
frame 1 from 0 dur=110
layer flame
erase all()
grid 6 8
.a..
.ya.
aywa
.aa.
end
frame 2 from 0 dur=150
layer flame
erase all()
grid 6 8
....
..a.
.ywa
.aa.
end
tag flicker 0 2 forward
```

For a small edit to the result, the patch below removes the tip at (7, 8) and adds one at (8, 8). Compare frames 0 and 1 afterwards.

```pxl
frame 1
layer flame
grid 7 8
_a
end
```

To see the frames, use MCP `look` with `mode: strip` (CLI: `pxl png FILE out.png --strip`), or `onion` to see what moved since the previous frame (CLI: `--onion --frame N`). Export a PNG sheet for a still preview (with `--scale N`, the `.json` atlas is in the scaled sheet's pixels). Use a GIF for timing. To judge dark outlines, preview on a background: `pxl png FILE out.png --strip --scale 4 --bg 3a3a4a`. pxl exports every frame in file order with its duration. Tags describe ranges and directions in the sprite and atlas. To preview a ping-pong cycle in GIF, put the return poses into actual frames.

Make room before animating: `canvas W H bottom` adds headroom above a character, and `offset DX DY` shifts the whole sprite and its named regions.

For independently moving parts, use separate layers and `move DX DY` on the intended cel. `copy REGION DX DY from=LAYER frame=N` stamps opaque source pixels without clearing old pixels. Clear stale pixels when replacing a pose.

## A walking character: one script, one layer per limb

Write the deliverable as one script that rebuilds the sprite from `sprite` on, and rerun it with `pxl eval FILE walk.pxl --new` (MCP: `new: true`) after each fix. Named regions don't survive between CLI runs anyway, and a rebuild leaves no `.bak` behind. `def` turns the per-frame statements into one call per pose, so a 6-frame walk stays about 30 lines:

```pxl
sprite 16 16
color k #1b1622
ramp bl #6b6478 #e8e2d0
layer far
layer body
layer near
def torso bob
  chest = rect(6, 3+bob, 5, 7)
  fill chest l
  fill outline(chest) k
end
def leg dx lift bob col
  bone = line(8, 9+bob, 9+dx/2, 12-lift, 8+dx, 15-lift, thin)
  fill outline(bone) - layer(body) k
  fill bone col
end
def pose fr nx nlift fx flift bob
  frame fr dur=120
  layer body
  erase all()
  torso bob
  layer near
  erase all()
  leg nx nlift bob l
  layer far
  erase all()
  leg fx flift bob b
end
pose 0  3 0 -3 0 0
pose 1  1 0 -1 2 1
pose 2 -1 0  1 1 0
pose 3 -3 0  3 0 0
pose 4 -1 2  1 0 1
pose 5  1 1 -1 0 0
tag walk 0 5
```

What makes it read:

- **`layer(NAME)` is a region.** `fill outline(bone) - layer(body) k` outlines a limb only against empty space, so the near leg's outline doesn't cut a line across the torso. It reads the named layer in the current frame, so draw the body first.
- **Near limbs light, far limbs dark.** Use one ramp: the near leg takes the light key (`l`), the far leg the dark one (`b`), on layers above and below the body. Without the value step, two crossing legs merge into one shape.
- **Thin limbs.** A 1 px `line` plus `outline` makes a skinny bone or robot leg. `line(…, thin)` drops the L-shaped double at each joint of a polyline. For a staircase drawn by hand, `erase color(k) - thin(color(k))` removes the doubles.
- **Feet on the baseline.** Contact plan for 6 frames (y 15 is the ground): frame 0 both feet down (near in front); 1 near foot down, far foot lifting; 2 near foot under the hip, far foot passing; 3 both down (far in front); 4 far foot down, near lifting; 5 far foot under, near passing. Lower the torso 1 px on the down frames (1 and 4). Check with `pxl info FILE --bounds`: the bottom row of every frame should be the same.

Reuse without a def:

- `copy all() 0 0 from=near frame=0 remap=l:b` stamps frame 0's near leg onto the current (far) layer with the dark key: the second half of a walk reuses the first half's shapes with the limbs swapped.
- `grid X Y clear` wipes the cel before stamping a redrawn part, instead of an `erase all()` before every grid. Short grid rows are padded with `.`, so a 1 px toe or crossguard needs no re-padding.
- `let hy = 22` and `for fr in 1..5 … end` cover a value or a loop; numbers in shapes take arithmetic (`rect(hx+1, hy*2, 3, 3)`), and in statements it goes in parentheses (`move (dx*2) 0`). Names need 2+ characters and replace that word everywhere, so don't reuse a layer or region name (`layer far` inside `def pose fr far` breaks).

## Preview a repeating tile

Use a 48×48 scratch canvas for a 16×16 tile. Draw the original in the upper-left 16×16 cells, then duplicate a fixed source rectangle to the other eight positions. A fixed rectangle keeps earlier copies out of the source.

```pxl
tile = rect(0, 0, 16, 16)
copy tile 16 0
copy tile 32 0
copy tile 0 16
copy tile 16 16
copy tile 32 16
copy tile 0 32
copy tile 16 32
copy tile 32 32
```

Look at the join across both axes and at the four-way corner. At 1×, notice any bright spot or diagonal that repeats every tile.

## Small-shape gotchas

- `circle(x, y, 1)` is a plus sign, not a dot. For a 2–4 px highlight, bubble or leaf cluster,
  use `rect` pieces (`rect(11,6,3,1) | rect(12,7,1,1)`) or a small `grid`.
- `grid … mirror` copies shading as well as shape, which lights a figure from the front. Draw
  the mirrored grid in one mid tone, name it, then shade it from one side with regions:

```pxl
sprite 12 10
ramp pqr #2a2238 #6a5a86
color k #120e18
grid 1 1 mirror name=figure
  ...kk
  ..kqq
  .kqqq
  .kqqq
  kqqqq
  kqqqq
  kqqqq
  .kkkk
end
cloth = color(q)
fill cloth - shift(figure, -3, -2) p   // shadow from the solid silhouette; scale the shift to the sprite
fill rim(cloth, top_left) & cloth r
```


## Labels, variants and transforms

```pxl
palette endesga32                    // keys 1..9, a..w; use a few per material
layer ui
fill text(2, 2, "LV 3") 1            // 3x5 font, 4 px per character, upper case
fill outline(text(2, 2, "LV 3")) 9   // a 1 px border keeps small text readable on any background
remap 1:j everywhere                 // recolour: the same sprite in another scheme
arrow = poly(2, 12, 6, 14, 2, 16)
fill arrow 7
rotate arrow 90                      // 90, 180 or 270, in place around the shape's centre
gem = rect(12, 12, 2, 2)
fill gem f
scale gem 2                          // whole factors only, from the shape's top-left
```

Rotate and scale only by whole steps: anything else smears pixel art. For a new angle of a
character, redraw the pose instead.
