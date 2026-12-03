# pxl

pxl is a headless pixel-art editor for `.aseprite` sprites, built for AI agents. An agent writes a short drawing script (named shapes, layers, frames) and reads back the result as a text grid or an image. The files open in Aseprite as normal.

One binary does two jobs: a command-line tool, and an MCP server that any MCP client can use.

| You want to | Go to |
|---|---|
| Install pxl | [Install](#install) |
| Let Claude Code draw with it | [Claude Code plugin](#claude-code-plugin-recommended) |
| Use another agent (Claude Desktop, Codex, Cursor…) | [Other MCP clients](#other-mcp-clients) |
| Write scripts yourself | [Command line](#command-line) |
| Build or change pxl | [Development](#development) |

## Install

Download the archive for your platform from [GitHub Releases](https://github.com/dunkbing/pxl/releases): Windows x64, and x64 or ARM64 for macOS and Linux. Each release has a `SHA256SUMS` file.

**macOS and Linux**

```sh
# pick one: macos-arm64, macos-x64, linux-x64, linux-arm64
platform=macos-arm64
version=v0.1.0
curl -fLO "https://github.com/dunkbing/pxl/releases/download/$version/pxl-$version-$platform.tar.gz"
tar -xzf "pxl-$version-$platform.tar.gz"
sudo mv pxl /usr/local/bin/      # or any folder on your PATH, e.g. ~/.local/bin
pxl spec                         # prints the drawing language: the install works
```

On macOS, a binary downloaded with a browser is quarantined. If macOS refuses to open it, run `xattr -d com.apple.quarantine "$(which pxl)"`. Downloads made with `curl` aren't quarantined.

**Windows (PowerShell)**

```powershell
$version = "v0.1.0"
Invoke-WebRequest "https://github.com/dunkbing/pxl/releases/download/$version/pxl-$version-windows-x64.zip" -OutFile pxl.zip
Expand-Archive pxl.zip -DestinationPath "$env:LOCALAPPDATA\pxl"
# add $env:LOCALAPPDATA\pxl to your PATH, open a new terminal, then:
pxl spec
```

To build from source instead, see [Development](#development).

> v0.1.0 predates `bare`, `pxl mcp <folder>` and the symlink guard. Until the next release, build from source to get them.

## Use pxl with an agent

The MCP server talks over standard input and output: `pxl mcp [folder]`.

**The workspace rule.** The server only reads and writes files inside its workspace: the folder you pass, or the folder it starts in. A path outside that folder, or through a symlink or junction inside it, is refused. Start it in your project or sprites folder.

### Claude Code plugin (recommended)

The plugin adds the MCP server and the `pixel-art` drawing skill in one step. Install the `pxl` binary first, because the plugin runs `pxl mcp` from your PATH.

```text
/plugin marketplace add dunkbing/pxl
/plugin install pxl@pxl
```

On Claude Code 2.1.275 or later, one line does both: `/plugin install pxl --marketplace dunkbing/pxl`.

Then ask for a sprite, for example: *"Draw a 32×32 knight with a 4-frame idle animation in sprites/knight.aseprite and export a GIF."* The server's workspace is the folder Claude Code runs in.

### Claude Code, MCP server only

```sh
claude mcp add pxl -- pxl mcp
```

Add `-s user` to make it available in every project. To get the drawing skill without the plugin, copy [`skills/pixel-art`](skills/pixel-art) into `~/.claude/skills/`.

### Other MCP clients

Every client starts the same command. Give the full path to `pxl` if it isn't on the client's PATH. Pass a folder when the client doesn't let you choose where the server starts.

**Claude Desktop.** Edit `claude_desktop_config.json`: `~/Library/Application Support/Claude/` on macOS, `%APPDATA%\Claude\` on Windows.

```json
{
  "mcpServers": {
    "pxl": { "command": "/usr/local/bin/pxl", "args": ["mcp", "/Users/you/sprites"] }
  }
}
```

**Codex CLI**

```sh
codex mcp add pxl -- pxl mcp
```

Or add it to `~/.codex/config.toml`:

```toml
[mcp_servers.pxl]
command = "pxl"
args = ["mcp"]
```

**Cursor.** Add it to `.cursor/mcp.json` in the project, or to `~/.cursor/mcp.json` for every project:

```json
{
  "mcpServers": {
    "pxl": { "command": "pxl", "args": ["mcp"] }
  }
}
```

**Any other client:** a stdio server with command `pxl` and arguments `mcp` or `mcp <folder>`.

### What the agent gets

| Tool | Does | Useful arguments |
|---|---|---|
| `eval` | Runs a script on a file and saves it. Any error changes nothing. Replies with what changed and the frame as a text grid | `file`, `code`, `look` (default true), `bare` |
| `look` | Shows a sprite: a text grid (exact, cheap), a PNG, or every frame side by side | `file`, `mode` (`grid`, `png`, `strip`), `frame`, `layer`, `scale`, `bare` |
| `tx` | Undoes the last eval, or saves and restores named snapshots | `file`, `op` (`undo`, `snap`, `restore`, `list`), `tag` |
| `export` | Writes a `.gif`, or a `.png` (a sprite sheet plus an Aseprite-style `.json` atlas when animated) | `file`, `out`, `scale` |

- **`bare: true`** returns grid rows without rulers or the legend, about 30% fewer tokens per reply. The rows paste straight into a `grid` block.
- **Instructions:** on connect, the server sends a short pixel-art checklist (one light, 1 px outlines, no lone pixels and so on), so agents avoid the usual tells of generated art.
- **The `pixel-art` skill** goes deeper: craft, colour, characters, animation, tiles, review, and pxl recipes. It's in [`skills/pixel-art`](skills/pixel-art).
- **Outside edits:** if someone edits a file in Aseprite while the agent works, pxl reloads it on the next call. The first save in a session keeps the previous file as `<file>.bak`.

## Command line

```text
pxl spec                                   the drawing language reference
pxl eval <file.aseprite> [script|-] [--look] [--frame N]
                                           run a script (stdin with -) and save; nothing is written on error
pxl look <file.aseprite> [--frame N] [--layer NAME] [--bare]
                                           text grid with rulers and legend
pxl info <file.aseprite>                   layers, frames, tags, palette keys
pxl png  <file.aseprite> <out.png> [--frame N] [--layer NAME] [--scale N]
pxl export <file.aseprite> <out.png|out.gif> [--scale N]
pxl mcp [folder]                           the MCP server
```

A script draws with named shapes and regions:

```text
sprite 16 16 indexed
ramp abcd #2a1a2e #ffe8a0         // four keys, dark to light, hue-shifted
body = circle(8, 9, 6)
fill body c
fill body - shift(body, -2, -2) b // shadow away from a top-left light
fill rim(body, top_left) & body d // lit edge
fill outline(body) a
```

Try the bundled example:

```sh
scratch=$(mktemp -d)
pxl eval "$scratch/slime.aseprite" testdata/slime.pxl --look
pxl export "$scratch/slime.aseprite" "$scratch/slime.gif" --scale 4
```

## Development

pxl builds with Odin **`dev-2026-12`** only. Odin's core library changes between monthly releases, so any other compiler stops at a version message first. On Linux, run `sh "$(odin root)/vendor/stb/src/build_stb.sh" unix` first if the compiler archive lacks the bundled image libraries.

```sh
odin build src -out:pxl
for package in ase lang raster view; do
  odin test "src/$package" || exit 1
done
node tests/mcp_smoke.mjs pxl      # end-to-end MCP check
claude plugin validate .           # the plugin and marketplace manifests
```

CI builds and tests every platform and publishes the release archives for `v*` tags. The plugin manifest is `.claude-plugin/plugin.json`, the marketplace is `.claude-plugin/marketplace.json`, and the skill is in `skills/pixel-art`.
