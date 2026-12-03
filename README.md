# pxl

A headless pixel-art editor for AI agents. An agent writes a short drawing script and reads the
result back as a text grid or an image. Files are normal `.aseprite` files, so you can open and
edit them in Aseprite.

One binary: a command-line tool and an MCP server.

## Why pxl

- **Whole sprites, not single pixels.** One `eval` call draws a whole sprite. The 4-frame
  animated potion in `demos/` is a 52-line script, saved in about 11 ms.
- **Cheap on tokens.** 4 tools: the whole tool list, language reference included, is about 5.3 KB
  (roughly 1,350 tokens). The agent reads its work back as text, not images: a 32x32 frame is about
  1.4 KB as a grid with rulers, about 1 KB with `bare`. It asks for a PNG only when it needs one.
- **Mistakes cost nothing.** A script either applies completely or not at all. Errors give the
  line, the column and a suggestion (`unknown region 'haed' (did you mean 'head'?)`). Undo and
  snapshots come built in.
- **Real Aseprite files.** No Aseprite install needed, and you can still open and edit every file
  in Aseprite. Round trips are tested against Aseprite itself, and layer blending matches
  Aseprite's own export within 2/255 for all 19 blend modes.
- **Lightweight.** One binary under 1 MB, no runtime, no dependencies.

## Same brief, three agents

Each agent got the same prompt: a 32x32 skeleton walking in a platformer, 6 frames, at most 12
colours, light from the top left, using pxl and its skill. The scripts in `demos/` rebuild each
sprite exactly.

| Claude Code (Claude Opus 5.5) | Codex (GPT-6) | Antigravity (Gemini 4 Hydrogen) |
|:-:|:-:|:-:|
| ![Skeleton walk by Claude Code](demos/skeleton-claude.gif) | ![Skeleton walk by Codex](demos/skeleton-codex.gif) | ![Skeleton walk by Antigravity](demos/skeleton-antigravity.gif) |
| 9 colours · ~15 evals · ~2 min | 9 colours · 5 evals · ~3 min | 12 colours · 7 evals · ~11 min |
| [script](demos/skeleton-claude.pxl) | [script](demos/skeleton-codex.pxl) | [script](demos/skeleton-antigravity.pxl) |

## Install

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
