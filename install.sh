#!/bin/sh
# Install pxl (macOS, Linux):
#   curl -fsSL https://raw.githubusercontent.com/dunkbing/pxl/main/install.sh | sh
# Options: PXL_VERSION=v0.2.1 (default: the latest release), PXL_INSTALL_DIR (default: ~/.local/bin)
set -eu

repo=dunkbing/pxl
dir=${PXL_INSTALL_DIR:-$HOME/.local/bin}
version=${PXL_VERSION:-}
if [ -z "$version" ]; then
	# /releases/latest redirects to /releases/tag/<version>
	version=$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/$repo/releases/latest" | sed 's|.*/tag/||')
fi

case "$(uname -s)-$(uname -m)" in
Darwin-arm64) platform=macos-arm64 ;;
Darwin-x86_64) platform=macos-x64 ;;
Linux-x86_64) platform=linux-x64 ;;
Linux-aarch64 | Linux-arm64) platform=linux-arm64 ;;
*)
	echo "pxl: no prebuilt binary for $(uname -s) $(uname -m); build from https://github.com/$repo" >&2
	exit 1
	;;
esac

name="pxl-$version-$platform.tar.gz"
url="https://github.com/$repo/releases/download/$version"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
echo "Downloading $name"
curl -fsSL --retry 2 -o "$tmp/$name" "$url/$name"
curl -fsSL --retry 2 -o "$tmp/SHA256SUMS" "$url/SHA256SUMS"
want=$(grep " $name\$" "$tmp/SHA256SUMS" | cut -d ' ' -f 1)
if command -v sha256sum >/dev/null 2>&1; then
	got=$(sha256sum "$tmp/$name" | cut -d ' ' -f 1)
else
	got=$(shasum -a 256 "$tmp/$name" | cut -d ' ' -f 1)
fi
if [ -z "$want" ] || [ "$want" != "$got" ]; then
	echo "pxl: checksum mismatch for $name: not installing it" >&2
	exit 1
fi
tar -xzf "$tmp/$name" -C "$tmp"
mkdir -p "$dir"
mv "$tmp/pxl" "$dir/pxl"
chmod +x "$dir/pxl"
"$dir/pxl" spec >/dev/null
echo "Installed pxl $version to $dir/pxl"

case ":$PATH:" in
*":$dir:"*) ;;
*) echo "Add it to your PATH: export PATH=\"$dir:\$PATH\"" ;;
esac

cat <<EOF

Connect it to your agent (an MCP stdio server: command pxl, args ["mcp"]):
  Claude Code   claude mcp add pxl -- pxl mcp     (or the plugin: /plugin marketplace add $repo)
  Codex         codex mcp add pxl -- pxl mcp
  Others        command "$dir/pxl", args ["mcp"] (or ["mcp", "/path/to/project"])

The server works on files inside the folder it starts in. The pixel-art skill comes
with it: agents read it with "pxl skill" or the MCP resources pxl://skill/...
EOF
