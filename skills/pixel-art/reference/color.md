# Colour

## Budgets (including the outline)

| Sprite | Colours | Per material |
|---|---|---|
| 16x16 | 4–8 | 2–3 steps; skin and hair 2 |
| 32x32 | 8–16 | 3–4 steps, plus a metal highlight |
| 48x48 | 12–24 | 4 steps |

Use the table as a starting budget. If a small sprite exceeds it, check for near-duplicate colors before cutting deliberately distinct tones.

## Ramps

- 3 steps (shadow, base, light) for small sprites; add a highlight for glossy materials.
  Long ramps only for metal and chrome.
- **Hue shift**: cool shadows and warm lights are a starting point for warm illumination. Pick the shift to suit the actual light, material, and palette.
- **Saturation**: try quieter tones for broad areas and reserve stronger ones for a focal accent.
- **Value** rises steadily; the darkest step is not pure black.
- Don't build ramps by mixing toward black and white: it goes muddy and chalky. A ramp that
  only darkens with one saturation is a generated-art tell.
- One good ramp can be duplicated and hue-rotated to make the others; ramps then harmonise.

pxl: `ramp abc #base` builds a hue-shifted ramp around a base (base = middle key);
`ramp abcd #dark #light` interpolates between two ends you choose.

## Value and contrast

- Value carries form: the sprite must still read in greyscale.
- Blue and purple look darker than yellow at the same value; compensate.
- Adjacent colours must stay distinguishable at 1x (roughly 10–20% apart in value).
- Large areas low saturation, small saturated accents. High saturation plus high brightness
  everywhere is the biggest mistake.

## Palettes

| Palette | Size | Use for |
|---|---|---|
| PICO-8 | 16 | bold toy-like retro sprites; a new indexed pxl sprite starts with opaque keys `1`–`g` plus transparency |
| Sweetie 16 | 16 | soft, hue-shifted general default for small games |
| Endesga 32 | 32 | characters plus environments; has skin, earth and grey ramps |
| Game Boy (4 greens) | 4 | value-only practice, very small sprites |

Hex codes (to bind with `color`):
- Sweetie 16: `#1a1c2c #5d275d #b13e53 #ef7d57 #ffcd75 #a7f070 #38b764 #257179 #29366f
  #3b5dc9 #41a6f6 #73eff7 #f4f4f4 #94b0c2 #566c86 #333c57`
- Endesga 32: `#be4a2f #d77643 #ead4aa #e4a672 #b86f50 #733e39 #3e2731 #a22633 #e43b44
  #f77622 #feae34 #fee761 #63c74d #3e8948 #265c42 #193c3e #124e89 #0099db #2ce8f5 #ffffff
  #c0cbdc #8b9bb4 #5a6988 #3a4466 #262b44 #181425 #ff0044 #68386c #b55088 #f6757a #e8b796
  #c28569`

Within a fixed palette, still pick 3–4 entries per material and leave the rest unused.
Using all 32 Endesga colours on one sprite is a smell.
