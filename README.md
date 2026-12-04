# pxl

A headless pixel-art editor for AI agents. An agent writes a short drawing script and reads the
result back as a text grid or an image. Files are normal `.aseprite` files, so you can open and
edit them in Aseprite.

One binary: a command-line tool and an MCP server.

## Why pxl

An agent drawing pixel art needs three things: to change many pixels per call, to see the result
cheaply, and to never wreck the file. pxl is built around those.

| | **pxl** | Aseprite MCP server ([aseprite-mcp](https://github.com/diivi/aseprite-mcp)) | Image generator |
|---|---|---|---|
| Tools the agent loads | **4**, about **5.9 KB** (~1,500 tokens) | 123, about 104 KB (~26,000 tokens) | – |
| One call draws | a whole sprite: the 6-frame skeleton below is 177 statements in one script | one shape, or a Lua script you write | a picture |
| Time | **4 ms** for that whole skeleton, process start included | ~50 ms per shape (Aseprite starts on every call) | not measured |
| Reads its work back | in the same reply: the frame as a text grid (32x32 is ~1.3 KB, ~1 KB bare) | with a separate call (pixel rows or PNG) | as an image |
| Output | real pixels on a palette, layers, frames, tags in `.aseprite` | `.aseprite` | an image that only looks pixelated: no grid, palette or frames |
| Needs installed | nothing: one binary under 1 MB | Aseprite and Python | a model and an API key |

Measured on an Apple M4 Mac on 2026-12-04: tool lists as the JSON from `tools/list` (tokens
at ~4 bytes each), pxl times as the median of 20 CLI runs, aseprite-mcp times over MCP after the
first call (the first took 271 ms).

- **Whole sprites, not single pixels.** A script draws shapes, regions and pasted grid rows on any
  layer and frame. `def`, `let` and `for` make a 6-frame walk 69 lines (see below); the 4-frame
  potion in `demos/` is 52 lines and saves in under 3 ms.
- **Cheap on tokens.** The whole tool list, language reference included, is about 1,500 tokens, and
  every `eval` reply already contains the result. Text grids are exact (one key per pixel), so the
  agent checks coordinates instead of guessing from an image. It asks for a PNG only when it needs
  one.
- **Mistakes cost nothing.** A script either applies completely or not at all. Errors give the
  line, the column and a suggestion (`unknown region 'haed' (did you mean 'head'?)`). Undo and
  snapshots come built in.
- **Real Aseprite files.** No Aseprite install needed, and you can still open and edit every file
  in Aseprite. Round trips are tested against Aseprite itself, and layer blending matches
  Aseprite's own export within 2/255 for all 19 blend modes.
- **Craft built in.** The pixel-art skill (palettes, shading, outlines, animation timing) ships in
  the binary for every agent. Every `eval` reply also flags what agents can't see in their own
  output: lone pixels, too many or near-duplicate colours, pixels that shimmer between frames,
  feet leaving the ground. Onion skins and frame strips are one flag away.

## Same brief, three agents

Each agent got the same prompt: a 32x32 skeleton walking in a platformer, 6 frames, at most 12
colours, light from the top left, using pxl and its skill. The scripts in `demos/` rebuild each
sprite exactly.

| Claude Code (Claude Opus 5.5) | Codex (GPT-6) | Antigravity (Gemini 4 Hydrogen) |
|:-:|:-:|:-:|
| ![Skeleton walk by Claude Code](demos/skeleton-claude.gif) | ![Skeleton walk by Codex](demos/skeleton-codex.gif) | ![Skeleton walk by Antigravity](demos/skeleton-antigravity.gif) |
| 9 colours · ~15 evals · ~2 min | 9 colours · 5 evals · ~3 min | 12 colours · 7 evals · ~11 min |
| [script](demos/skeleton-claude.pxl) | [script](demos/skeleton-codex.pxl) | [script](demos/skeleton-antigravity.pxl) |

The same brief redrawn with v0.2.2, where `def` turns each frame into one line
(`pose 2 110 -1 0 2 1 -1`): 69 lines instead of 173, 6 colours,
[script](demos/skeleton-claude-v022.pxl).

![Skeleton walk redrawn with pxl 0.2.2](demos/skeleton-claude-v022.gif)

## Install

**Fastest: paste this into your agent** (Claude Code, Codex, Cursor, Gemini CLI...):

```text
Set up pxl for yourself by following https://github.com/dunkbing/pxl#install: install it, connect it as an MCP server (or use the pxl CLI if that needs a restart), and read its drawing skill with `pxl skill`. Then tell me you're ready to draw.
```

Or do it yourself:

**Claude Code**: install the plugin; it brings everything (MCP tools, the `pixel-art` skill,
and the `pxl` binary, downloaded on first use):

```text
/plugin marketplace add dunkbing/pxl
/plugin install pxl@pxl
```

Set `PXL_BIN=/path/to/pxl` to make the plugin use your own build.

**Any other agent** (Codex, Cursor, Claude Desktop, Gemini CLI...): install the binary, then add
an MCP stdio server with command `pxl` and args `["mcp"]`. The installer prints the exact setup.

```sh
curl -fsSL https://raw.githubusercontent.com/dunkbing/pxl/main/install.sh | sh    # macOS, Linux
codex mcp add pxl -- pxl mcp                                                     # e.g. Codex
```

On Windows: `irm https://raw.githubusercontent.com/dunkbing/pxl/main/install.ps1 | iex`.
Or download an archive from [Releases](https://github.com/dunkbing/pxl/releases) (`SHA256SUMS` included).

The skill comes with the binary, so every agent gets it: `pxl skill` prints it, and MCP clients
can read it as resources (`pxl://skill/SKILL`, `pxl://skill/craft`, ...).

## Use with an agent

Ask: *"Draw a 32x32 knight with a 4-frame idle in sprites/knight.aseprite and export a GIF."*

The server only touches files inside its folder (no paths outside it, no symlinks).

| Tool | What it does |
|---|---|
| `eval` | Runs a script on a file and saves it; any error changes nothing. Replies with the frame as a text grid (`bare: true` for rows only, ~30% fewer tokens) |
| `look` | The sprite as a text grid, a PNG, or all frames side by side |
| `tx` | Undo the last eval; save and restore named snapshots |
| `export` | `.gif`, or `.png` (a sprite sheet plus a `.json` atlas when animated) |

If someone edits the file in Aseprite meanwhile, pxl reloads it on the next call. The first save
keeps the old file as `<file>.bak` (not when `new: true` rebuilds it from scratch). The craft skill is in [`skills/pixel-art`](skills/pixel-art).

## Command line

```text
pxl eval <file.aseprite> [script|-] [--new] [--quiet] [--look [look options]]
                                   run a script and save (nothing written on error);
                                   --new starts over from a script that begins with sprite
                                   (no .bak); --quiet: a one-line OK; --look takes the
                                   look options below
pxl look <file.aseprite> [--frame N] [--layer NAME] [--bare] [--crop x,y,w,h]
                                   text grid; --crop prints a paste-ready grid block
pxl info <file.aseprite> [--bounds]   --bounds: each frame's opaque box
pxl lint <file.aseprite>                  lone pixels, colour budget, near-duplicates, shimmer, baseline
pxl png <file.aseprite> <out.png> [--frame N] [--scale N] [--strip | --onion] [--bg RRGGBB]
                                   --strip: all frames in a row; --onion: what moved;
                                   --bg: preview on a background colour
pxl export <file.aseprite> <out.gif|out.png> [--scale N]
                                   the .json atlas of a sheet is in the scaled pixels
pxl spec                                       the language reference
pxl skill [topic]                              the pixel-art skill
pxl mcp [folder]                               the MCP server
```

A script:

```text
sprite 16 16 indexed
ramp abcd #2a1a2e #ffe8a0         // four colours, dark to light, hue-shifted
body = circle(8, 9, 6)
fill body c
fill body - shift(body, -2, -2) b // shadow away from a top-left light
fill rim(body, top_left) & body d // lit edge
fill outline(body) a
```

`def NAME ARGS … end`, `let` and `for fr in 0..5 … end` keep multi-frame scripts short; `pxl spec`
has the whole language. More: `testdata/slime.pxl`, `demos/*.pxl`, and the walk cycle in
`pxl skill pxl-recipes`.
