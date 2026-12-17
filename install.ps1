# ai-usage (Windows) one-line installer:
#   irm https://raw.githubusercontent.com/rlatmdqja0218/ai-usage/main/install.ps1 | iex
# - No admin rights. Installs to %LOCALAPPDATA%\Programs\ai-usage and starts it.
# - Downloads the exe from this repo's newest windows-v* GitHub release and checks its SHA-256 first.
# - Running it again updates to the latest version.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$repo = 'rlatmdqja0218/ai-usage'
if ($env:AIUSAGE_REPO) { $repo = $env:AIUSAGE_REPO }

$arch = 'x64'
try {
    if ([System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture -eq 'Arm64') { $arch = 'arm64' }
} catch {
    if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64' -or $env:PROCESSOR_ARCHITEW6432 -eq 'ARM64') { $arch = 'arm64' }
}

$dir = Join-Path $env:LOCALAPPDATA 'Programs\ai-usage'
$exe = Join-Path $dir 'ai-usage.exe'
$tmp = "$exe.download"
# Mac and Windows have separate versions: take the newest release tagged windows-v*
$rels = Invoke-RestMethod -UseBasicParsing -Uri "https://api.github.com/repos/$repo/releases?per_page=30" -Headers @{ 'User-Agent' = 'ai-usage-installer' }
$rel = $rels | Where-Object { $_.tag_name -like 'windows-v*' -and -not $_.draft } | Select-Object -First 1
if (-not $rel) { throw "ai-usage: no Windows release found." }
$base = "https://github.com/$repo/releases/download/$($rel.tag_name)/ai-usage-windows-$arch.exe"

Write-Host "ai-usage: downloading $($rel.tag_name) ($arch)..."
New-Item -ItemType Directory -Force -Path $dir | Out-Null
Invoke-WebRequest -UseBasicParsing -Uri $base -OutFile $tmp
Invoke-WebRequest -UseBasicParsing -Uri "$base.sha256" -OutFile "$tmp.sha256"
$want = ((Get-Content -Raw "$tmp.sha256") -split '\s+')[0].Trim().ToLower()
Remove-Item -Force "$tmp.sha256"
$got = (Get-FileHash -Algorithm SHA256 $tmp).Hash.ToLower()
if ($want -ne $got) {
    Remove-Item -Force $tmp
    throw "ai-usage: checksum mismatch, nothing was installed."
}

Get-Process -Name 'ai-usage' -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Milliseconds 300
Move-Item -Force $tmp $exe
Start-Process -FilePath $exe

$claude = Join-Path $env:USERPROFILE '.claude\.credentials.json'
if ($env:CLAUDE_CONFIG_DIR) { $claude = Join-Path $env:CLAUDE_CONFIG_DIR '.credentials.json' }
$codex = Join-Path $env:USERPROFILE '.codex\auth.json'
if ($env:CODEX_HOME) { $codex = Join-Path $env:CODEX_HOME 'auth.json' }

Write-Host "ai-usage: installed to $exe and started."
if (-not (Test-Path $claude) -and -not (Test-Path $codex)) {
    Write-Host "ai-usage: sign in to Claude Code (claude) or Codex (codex) first; usage appears after that."
}
Write-Host "ai-usage: on Windows 11 new tray icons start in the hidden area (^). Drag them onto the taskbar to keep them visible."
