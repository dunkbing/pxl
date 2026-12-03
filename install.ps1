# Install pxl (Windows, PowerShell):
#   irm https://raw.githubusercontent.com/dunkbing/pxl/main/install.ps1 | iex
# Options: $env:PXL_VERSION = 'v0.2.1' (default: the latest release),
#          $env:PXL_INSTALL_DIR (default: %LOCALAPPDATA%\pxl, added to your user PATH)
$ErrorActionPreference = 'Stop'
$repo = 'dunkbing/pxl'
$dir = if ($env:PXL_INSTALL_DIR) { $env:PXL_INSTALL_DIR } else { Join-Path $env:LOCALAPPDATA 'pxl' }
$version = $env:PXL_VERSION
if (-not $version) {
  # /releases/latest redirects to /releases/tag/<version>
  $req = [Net.HttpWebRequest]::Create("https://github.com/$repo/releases/latest")
  $req.AllowAutoRedirect = $false
  $res = $req.GetResponse()
  $version = ($res.Headers['Location'] -split '/tag/')[-1]
  $res.Close()
}
$name = "pxl-$version-windows-x64.zip"
$url = "https://github.com/$repo/releases/download/$version"
$tmp = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid())
New-Item -ItemType Directory -Path $tmp | Out-Null
try {
  Write-Host "Downloading $name"
  Invoke-WebRequest "$url/$name" -OutFile (Join-Path $tmp $name) -UseBasicParsing
  $sums = (Invoke-WebRequest "$url/SHA256SUMS" -UseBasicParsing).Content
  if ($sums -is [byte[]]) { $sums = [Text.Encoding]::UTF8.GetString($sums) }
  $want = ($sums -split "`n" | Where-Object { $_ -match (' ' + [regex]::Escape($name) + '\s*$') } | Select-Object -First 1) -split '\s+' | Select-Object -First 1
  $got = (Get-FileHash (Join-Path $tmp $name) -Algorithm SHA256).Hash
  if (-not $want -or $got -ne $want.ToUpper()) { throw "checksum mismatch for ${name}: not installing it" }
  Expand-Archive (Join-Path $tmp $name) -DestinationPath $tmp -Force
  New-Item -ItemType Directory -Path $dir -Force | Out-Null
  Move-Item (Join-Path $tmp 'pxl.exe') (Join-Path $dir 'pxl.exe') -Force
} finally {
  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
if (($userPath -split ';') -notcontains $dir) {
  [Environment]::SetEnvironmentVariable('Path', "$userPath;$dir", 'User')
  Write-Host "Added $dir to your user PATH (open a new terminal to use it)"
}
Write-Host "Installed pxl $version to $dir\pxl.exe"
Write-Host @"

Connect it to your agent (an MCP stdio server: command pxl, args ["mcp"]):
  Claude Code   claude mcp add pxl -- pxl mcp     (or the plugin: /plugin marketplace add $repo)
  Codex         codex mcp add pxl -- pxl mcp
  Others        command "$dir\pxl.exe", args ["mcp"] (or ["mcp", "C:\path\to\project"])

The server works on files inside the folder it starts in. The pixel-art skill comes
with it: agents read it with "pxl skill" or the MCP resources pxl://skill/...
"@
