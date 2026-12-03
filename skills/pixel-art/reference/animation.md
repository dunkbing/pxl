# Animation

## Starting points for frame counts and timing

| Action | Frames | Timing (ms) |
|---|---|---|
| Idle (breathing) | 2–4 small, 8 large | hold ~300–400 on the rest pose; Slynyrd's 8-frame idle: 100 x4 rising, 50 x4 falling |
| Walk (side) | 8 ideal; 6 or 4 (keys only) work | ~100–150 per frame for small sprites |
| Walk (small, 3 drawings) | pass, R, pass, L | 100–150 |
| Run (side) | 8 at 80, or 6, or 4 at 160 | halve the frames, double the duration |
| Run (top-down) | 6, head bob -1, -1, +2 | |
| Sword attack | 6 | 100, 50, 50, 50, 100, 50 |
| Spear attack | 6 | 200, 50, 50, 50, 150, 50 |
| Hammer attack | 6 | 250, 50, 50, 50, 300, 100 |
| Landing | | hold ground contact ~300 |

- **Uneven timing beats extra frames.** Hold key poses and extremes; keep in-betweens short.
  Falling frames faster than rising ones make gravity feel real.
- Snappy game animation uses few in-betweens. Uniform timing on every frame is a tell.
- If the target engine needs frame-aligned timing, match its tick rate. GIF delays are rounded to 10 ms by pxl. Review the exported loop at the intended speed.

## Key poses

- The motion must read from the key poses alone; add in-betweens only after.
- Walk: contact (front heel touches, limbs apart), down (weight settles), pass (legs cross),
  and up (body pushes off). Keep the supporting foot planted during contact and let the
  arms swing opposite the legs. Compare the silhouette of each key pose.
- Attack: anticipation (1 frame, can be held) → smear (1–3 fast frames) → follow-through (held
  longer, 1 px further into the target) → recovery. Heavy weapons: longer anticipation and
  recovery. Too much anticipation feels like input lag.

## Volume, squash, secondary motion

- Squash on anticipation and contact, stretch at the fastest moments, along the motion.
  Compare the apparent volume between poses. A large unexpected change in opaque area can
  flag a redraw error, while foreshortening and smears can change it intentionally.
- Drive everything from the torso; hair, cloth and limbs follow and can lag a frame.
- **Don't shift the whole sprite for an idle: it floats.** Keep the feet planted; move the
  upper body, head or hair by a pixel.
  Floating characters (spirits, flyers, hovering enemies) are the exception: the whole-body
  bob is the point. Hold the top and bottom of the bob longest and let trailing parts
  (a hem, a scythe, a tail) follow a frame later.

## Cloth, hems, tails and hair

- A ripple is a wave that travels from the root to the tip: keep the root fixed, move the
  middle a pixel, and move the tip the most, one frame later than the middle.
- 3–4 shapes cycled are enough at small sizes; 1–2 px of movement reads, more looks rubbery.
- Shade the ripple with the same light every frame, or the folds shimmer.

## Boiling and drift

- Boiling: outline or face pixels changing between frames where nothing moves. It shimmers.
- Fix: copy unchanged parts exactly from the previous frame (`frame N from M`), move whole
  parts (`move`, `copy`), keep the canvas size and pivot fixed, don't add colours per frame.
- Check: look at the `strip`, or the onion view (`pxl png FILE out.png --onion --frame N`);
  changed pixels should sit only on the moving parts.
- Existing sprites may have linked cels. Editing their shared artwork can affect multiple
  frames. Check the other frames and use an independent cel for a frame-specific change.

## Smears

One smear frame is usually enough; up to 2–3 at 50 ms for fast attacks. Draw them as sharp,
angular shapes. No smear on anticipation or recovery.

## In pxl

1. Rig: one layer per moving part (`layer legs`, `layer upper`, `layer arm`). Far limbs go
   below the body in a darker key, near limbs above it in a lighter one, so crossing limbs
   stay two shapes. A worked 6-frame walk is in the pxl recipes.
2. Draw the rest pose in frame 0; name the parts as regions.
3. `frame 1 from 0 dur=...` then `layer X` + `move dx dy` or redraw only that part.
4. Set frame durations, compare a `look` strip, then play the exported GIF. Tags document
   ranges and directions, while the GIF plays frames in file order. Include return poses
   as frames when that order needs to reproduce ping-pong playback.
