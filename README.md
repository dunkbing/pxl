# pxl

pxl is a headless pixel-art editor for `.aseprite` sprites. Its drawing language supports named shapes, layers, and animation. The same binary also provides an MCP server over standard input and output.

Build and try it from the repository root with Odin installed.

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
