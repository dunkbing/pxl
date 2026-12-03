# pxl

pxl is a headless pixel-art editor for `.aseprite` sprites. Its drawing language supports named shapes, layers, and animation. The same binary also provides an MCP server over standard input and output.

Download the archive for your platform from [GitHub Releases](https://github.com/dunkbing/pxl/releases). Extract it and run `./pxl spec` on macOS or Linux, or `.\pxl.exe spec` in PowerShell. Releases include Windows x64 and both x64 and ARM64 for macOS and Linux, along with SHA-256 checksums.

Build and try it from the repository root with Odin `dev-2026-11a` installed.
On Linux, run `sh "$(odin root)/vendor/stb/src/build_stb.sh" unix` first if the compiler archive lacks the bundled image libraries.

```sh
odin build src -out:pxl
scratch=$(mktemp -d)
./pxl eval "$scratch/slime.aseprite" testdata/slime.pxl
./pxl look "$scratch/slime.aseprite"
./pxl export "$scratch/slime.aseprite" "$scratch/slime.gif" --scale 4
./pxl spec
```

Run the tests from the repository root.

```sh
for package in ase lang raster view; do
  odin test "src/$package" || exit 1
done
```
