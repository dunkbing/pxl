# pxl

A headless pixel-art editor for AI agents. An agent writes a short drawing script and reads the
result back as a text grid or an image. Files are normal `.aseprite` files, so you can open and
edit them in Aseprite.

One binary: a command-line tool and an MCP server.

## Why pxl

- **Whole sprites, not single pixels.** One `eval` call draws a whole sprite. The 4-frame
  animated potion in `demos/` is a 52-line script, saved in about 11 ms.
- **Cheap on tokens.** 4 tools: the whole tool list, language reference included, is about 4.7 KB
  (roughly 1,200 tokens). The agent reads its work back as text, not images: a 32x32 frame is about
  1.4 KB as a grid with rulers, about 1 KB with `bare`. It asks for a PNG only when it needs one.
- **Mistakes cost nothing.** A script either applies completely or not at all. Errors give the
  line, the column and a suggestion (`unknown region 'haed' (did you mean 'head'?)`). Undo and
  snapshots come built in.
- **Real Aseprite files.** No Aseprite install needed, and you can still open and edit every file
  in Aseprite. Round trips are tested against Aseprite itself, and layer blending matches
  Aseprite's own export within 2/255 for all 19 blend modes.
- **Lightweight.** One binary under 1 MB, no runtime, no dependencies.

## Install

Download your platform's archive from [Releases](https://github.com/dunkbing/pxl/releases)
(macOS, Linux, Windows; `SHA256SUMS` included).

```sh
# macos-arm64, macos-x64, linux-x64 or linux-arm64
v=v0.2.1 p=macos-arm64
curl -fL "https://github.com/dunkbing/pxl/releases/download/$v/pxl-$v-$p.tar.gz" | tar -xz
sudo mv pxl /usr/local/bin/
pxl spec    # prints the drawing language
```

On Windows, unzip `pxl-$v-windows-x64.zip` into a folder on your `PATH`.
On macOS, if you downloaded with a browser and the binary is blocked, run
`xattr -d com.apple.quarantine "$(which pxl)"`.

## Use with an agent

**Claude Code**: the plugin is the whole setup. No separate install needed.

```text
/plugin marketplace add dunkbing/pxl
/plugin install pxl@pxl
```

Then ask: *"Draw a 32x32 knight with a 4-frame idle in sprites/knight.aseprite and export a GIF."*

The plugin gives Claude the MCP tools (working in your project folder), the `pixel-art` skill,
and the `pxl` command in its shell. On first use it downloads the pxl release matching the
plugin version (checksum-verified) into `~/.cache/pxl/`. To use your own build instead, set
`PXL_BIN=/path/to/pxl`.

**Any other MCP client** (Claude Desktop, Codex, Cursor...): a stdio server with command `pxl`
and arguments `["mcp"]`, or `["mcp", "/path/to/sprites"]` if the client can't choose the folder it
starts in. Use the full path to `pxl` if it isn't on the client's `PATH`. For example:

```sh
claude mcp add pxl -- pxl mcp      # or: codex mcp add pxl -- pxl mcp
```

The server only touches files inside its folder (no paths outside it, no symlinks).

| Tool | What it does |
|---|---|
| `eval` | Runs a script on a file and saves it; any error changes nothing. Replies with the frame as a text grid (`bare: true` for rows only, ~30% fewer tokens) |
| `look` | The sprite as a text grid, a PNG, or all frames side by side |
| `tx` | Undo the last eval; save and restore named snapshots |
| `export` | `.gif`, or `.png` (a sprite sheet plus a `.json` atlas when animated) |

If someone edits the file in Aseprite meanwhile, pxl reloads it on the next call. The first save
keeps the old file as `<file>.bak`. The craft skill is in [`skills/pixel-art`](skills/pixel-art).

## Command line

```text
pxl eval <file.aseprite> [script|-] [--look] [--new]
                                   run a script and save (nothing written on error;
                                   --new starts over from a script that begins with sprite)
pxl look <file.aseprite> [--frame N] [--layer NAME] [--bare] [--crop x,y,w,h]
                                   text grid; --crop prints a paste-ready grid block
pxl info <file.aseprite>
pxl png <file.aseprite> <out.png> [--frame N] [--scale N] [--strip | --onion]
                                   --strip: all frames in a row; --onion: what moved
pxl export <file.aseprite> <out.gif|out.png> [--scale N]
pxl spec                                       the language reference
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

More: `testdata/slime.pxl`, `demos/*.pxl`.

## Development

Needs Odin **`dev-2026-12`** exactly (other versions stop with a message). On Linux, first run
`sh "$(odin root)/vendor/stb/src/build_stb.sh" unix` if your Odin lacks the image libraries.

```sh
odin build src -out:pxl
for p in ase lang raster view; do odin test "src/$p" || exit 1; done
node tests/mcp_smoke.mjs pxl
```

CI builds every platform and publishes release archives for `v*` tags.
