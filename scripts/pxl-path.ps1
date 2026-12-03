# Used by bin/pxl.cmd: make sure the pxl release matching the plugin's version is in
# %LOCALAPPDATA%\pxl\v<version>\ (downloaded and checksum-verified on first use), then
# print the path to pxl.exe. Messages go to stderr; stdout carries only the path.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$version = (Get-Content -Raw (Join-Path $root '.claude-plugin\plugin.json') | ConvertFrom-Json).version
$dir = Join-Path $env:LOCALAPPDATA "pxl\v$version"
$exe = Join-Path $dir 'pxl.exe'
if (-not (Test-Path $exe)) {
  $name = "pxl-v$version-windows-x64.zip"
  $url = "https://github.com/dunkbing/pxl/releases/download/v$version"
  $tmp = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid())
  New-Item -ItemType Directory -Path $tmp | Out-Null
  try {
    [Console]::Error.WriteLine("pxl: first run, downloading $name")
    Invoke-WebRequest "$url/$name" -OutFile (Join-Path $tmp $name) -UseBasicParsing
    $sums = (Invoke-WebRequest "$url/SHA256SUMS" -UseBasicParsing).Content
    if ($sums -is [byte[]]) { $sums = [Text.Encoding]::UTF8.GetString($sums) }
    $want = ($sums -split "`n" | Where-Object { $_ -match (' ' + [regex]::Escape($name) + '\s*$') } | Select-Object -First 1) -split '\s+' | Select-Object -First 1
    $got = (Get-FileHash (Join-Path $tmp $name) -Algorithm SHA256).Hash
    if (-not $want -or $got -ne $want.ToUpper()) { throw "checksum mismatch for $name: refusing to run it" }
    Expand-Archive (Join-Path $tmp $name) -DestinationPath $tmp -Force
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    Move-Item (Join-Path $tmp 'pxl.exe') $exe -Force
  } finally {
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
  }
}
Write-Output $exe
