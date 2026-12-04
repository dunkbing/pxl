# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

pxl is a headless pixel-art editor for AI agents, written in Odin: one binary that is both a CLI
and an MCP server (stdio). Agents write a small line-based drawing language; files are real
`.aseprite` files that must keep round-tripping with Aseprite.

## Commands

```sh
odin build src -out:pxl                       # dev build (needs Odin dev-2026-12 exactly; main.odin #asserts it)
odin build src -out:pxl -o:size               # what CI releases (~0.8-1.1 MB); keep it near 1 MB
odin test src/lang                            # one package: ase, lang, lint, raster, view
odin test src/lang -define:ODIN_TEST_NAMES=lang.subagent_feedback_fixes   # one test
node tests/mcp_smoke.mjs ./pxl                # end-to-end MCP check over stdio (run after building)
claude plugin validate .                      # plugin + marketplace manifests
./pxl spec                                    # the language reference agents see
```

Tests read `testdata/` relative to the repo root, so run them from there. `testdata/expected/*.png`
are frames exported by Aseprite itself; `odin test src/view` compares pxl's compositing against
them (tolerance 2/255). The scripts that regenerate them with an Aseprite install
(`tests/gen_corpus.sh`, `tests/parity.sh`, `testdata/gen.lua`) are local-only for now.

On Linux, Odin's bundled stb image libraries may need building first:
`sh "$(odin root)/vendor/stb/src/build_stb.sh" unix`. CI rebuilds the macOS ones with
`lipo -segalign` because Odin dev-2026-12 ships them unaligned for the macos-15 linker.

## Architecture

Packages under `src/`, dependencies pointing down only:

- `doc`: the sprite model, mirroring Aseprite's (layers, frames, cels, tags, palette, user data).
  `keys.odin` maps palette entries to one-character keys; the grid view and the language share
  it, so a grid printed by `look` is valid input for a `grid ... end` block.
- `ase`: `.aseprite` reader/writer. The file is the source of truth. Chunks pxl doesn't model
  (tilesets, slices, colour profile, unknown) are kept as `Raw_Chunk` bytes with their user
  data and written back unchanged. The writer emits chunks in Aseprite's own order; User Data
  chunks attach to the chunk before them, so order matters. Cels are written uncompressed.
- `raster`: canvas-sized `[]bool` masks (shapes, set operations, outline/edge, flood) and
  painting that grows trimmed cels (Aseprite stores cels cropped with an x/y offset).
- `view`: compositing (all 19 Aseprite blend modes), text grid, PNG (vendor stb), GIF encoder,
  sheet + JSON atlas, strip and onion views. Over a semi-transparent backdrop Aseprite does not
  follow W3C; the blend weight `ab + ab*as - ab*ab*as` in `blend.odin` was derived from its output.
- `lang`: the drawing language. Statements run one line at a time against a `State` (sprite,
  current layer/frame, named regions, report). There is no AST: `run` tokenizes and executes
  directly; `grid`/`def`/`for` blocks are collected by line. On error the sprite is half-edited:
  callers make it atomic (the CLI writes only on success; MCP snapshots with `ase.write` and
  restores with `ase.read`). `spec.odin` is the reference embedded in the MCP `eval` tool
  description, so every line costs tokens in every agent session.
- `lint`: checks appended to eval replies (lone pixels, colour budget, near-duplicates, shimmer
  between frames, baseline). Findings are hints, not errors.
- `skill`: `#load`s `skills/pixel-art/*.md` into the binary (`pxl skill`, MCP resources
  `pxl://skill/...`). Editing the skill needs a rebuild to reach agents outside Claude Code.
- `mcp`: JSON-RPC over stdio. One message per line and nothing else on stdout. Each file gets a
  session (sprite, regions, cursor, undo snapshots); the file is reloaded when it changes on disk
  (e.g. saved in Aseprite). Paths must stay inside the workspace folder; symlinks are refused.
  Strings parsed from a request live in the temp allocator: clone anything stored in a session.
- `main.odin`: the CLI commands.

## Releasing

Bump `VERSION` in `src/mcp/mcp.odin` and `version` in `.claude-plugin/plugin.json` together, then
push a `vX.Y.Z` tag; CI fails if the tag and `plugin.json` differ. The plugin's launcher
(`bin/pxl`, `bin/pxl.cmd` + `scripts/pxl-path.ps1`) downloads the release named in
`plugin.json`, so that version must be a published release. `install.sh`/`install.ps1` install the
latest release. The release job needs all five platform builds; GitHub's macOS arm64 runners
sometimes never start, in which case rerun the failed job.

## Constraints

- Keep the tool lean: no dependencies beyond Odin core and vendor stb, and the release binary
  around 1 MB. Check the size cost of a feature before adding it.
- Anything that writes `.aseprite` must keep the Aseprite round trip intact.

## Gotchas

- Odin: `for i in 0 ..< f()` re-evaluates `f()` every iteration; constant strings can't be indexed
  by a variable (use `@(rodata) X := "..."`); `fmt` format strings need `{{` for a literal `{`;
  raw strings delimited by backticks can't contain backticks.
- Aseprite writes the old 0x0004 palette chunk (not 0x2019) when no colour needs alpha, writes
  tags before layers, and follows a tileset with one user data chunk per tile.
- In Aseprite's Lua API, set `layer.blendMode` with `BlendMode.*` names; numbers give garbage.
