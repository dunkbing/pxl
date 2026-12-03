# Characters

## Proportions (heads tall)

| Canvas | Heads | Notes |
|---|---|---|
| 8x8 | 1–1.5 | an icon of a character |
| 16x16 | 2–3 | head ~40–50% of the height; character 12–13 px tall in the cell |
| 24x24 | 2.5–3.5 | |
| 32x32 | 3–4 | still big heads; a chibi has a ~16 px head |
| 48x48+ | 4–6 | room for anatomy |
| small top-down | head 1/3–1/2 of the sprite | realistic proportions read as stick figures |

- Decide the head count first, then write the y-ranges of head, torso and legs as numbers
  before drawing.
- The cell includes the outline: a 16x16 cell with an outline leaves 14x14 inside.
- Leave 1 px of headroom for idle bob and squash.
- Arms can be 1 px if they contrast with the torso; legs 2 px so they read as two.
- Avoid the mannequin: stacked head, chest and hips with straight parallel arms. Tilt the
  head, shift the weight, angle an arm.

## Faces and eyes

| Sprite | Eye |
|---|---|
| 8–16 px | 1x1, colour only |
| 16x16 | 1x2 or 2x1; front view: two eye pixels with skin between |
| 32x32 | 2x2 or 2x3 with a glint: allows blinks and glances |
| 48+ / portraits | 3x3+: pupil, iris, lid |

- Keep eyes at least 1 px apart. Side view shows one eye.
- Keep a skin pixel between an eye and a dark brim, hood or mask edge; a dark eye touching
  dark outline vanishes at 1x.
- Expression lives in eye openness, brow slope and mouth shape, 1–3 px each.
- At 16 px skip mouths, teeth and pupils unless essential. 2x2 eyes and helmet-shaped hair on
  a portrait are generated-art tells.
- Pupil position decides where the character looks: place it on purpose.

## Facing

- Side-view games: draw facing right, mirror for left, unless gear is asymmetric.
- Top-down: at least 4 directions (down, up, side, mirrored side). Diagonals mostly for big
  sprites.
- Never rotate pixel art algorithmically: redraw each angle.
- A perfectly mirrored front view looks like a statue: break symmetry with the light, the
  hair, a held item or the pose.

## Design

- Silhouette first: a character should be recognisable by outline alone.
- Give the key prop (sword, staff) enough pixels to read: models routinely draw weapons that
  read as something else.
- Separate materials (skin, cloth, metal, hair) by hue and value, each with its own ramp.
