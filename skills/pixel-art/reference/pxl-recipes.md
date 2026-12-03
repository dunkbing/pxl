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

To see the frames, use MCP `look` with `mode: strip` (CLI: `pxl png FILE out.png --strip`), or `onion` to see what moved since the previous frame (CLI: `--onion --frame N`). Export a PNG sheet for a still preview. Use a GIF for timing. pxl exports every frame in file order with its duration. Tags describe ranges and directions in the sprite and atlas. To preview a ping-pong cycle in GIF, put the return poses into actual frames.

Make room before animating: `canvas W H bottom` adds headroom above a character, and `offset DX DY` shifts the whole sprite and its named regions.

For independently moving parts, use separate layers and `move DX DY` on the intended cel. `copy REGION DX DY from=LAYER frame=N` stamps opaque source pixels without clearing old pixels. Clear stale pixels when replacing a pose.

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

