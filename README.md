# pxl

A headless pixel-art editor for AI agents. An agent writes a short drawing script and reads the
result back as a text grid or an image. Files are normal `.aseprite` files, so you can open and
edit them in Aseprite.

One binary: a command-line tool and an MCP server.

## Install

Download your platform's archive from [Releases](https://github.com/dunkbing/pxl/releases)
(macOS, Linux, Windows; `SHA256SUMS` included).

```sh
# macos-arm64, macos-x64, linux-x64 or linux-arm64
v=v0.1.0 p=macos-arm64
curl -fL "https://github.com/dunkbing/pxl/releases/download/$v/pxl-$v-$p.tar.gz" | tar -xz
sudo mv pxl /usr/local/bin/
pxl spec    # prints the drawing language
```

On Windows, unzip `pxl-$v-windows-x64.zip` into a folder on your `PATH`.
On macOS, if you downloaded with a browser and the binary is blocked, run
`xattr -d com.apple.quarantine "$(which pxl)"`.

## Use with an agent

**Claude Code** (MCP server + the `pixel-art` skill):

```text
/plugin marketplace add dunkbing/pxl
/plugin install pxl@pxl
```

Then ask: *"Draw a 32x32 knight with a 4-frame idle in sprites/knight.aseprite and export a GIF."*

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
pxl eval <file.aseprite> [script|-] [--look]   run a script and save (nothing written on error)
pxl look <file.aseprite> [--frame N] [--layer NAME] [--bare]
pxl info <file.aseprite>
pxl png <file.aseprite> <out.png> [--frame N] [--scale N]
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
