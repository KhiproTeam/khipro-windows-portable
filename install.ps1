<#
Khipro Portable installer/updater.

Downloads the latest khipro.exe from GitHub releases into %LOCALAPPDATA%\Khipro
and creates a Startup shortcut that points there. Keeping the exe out of the
Startup folder matters: Startup opens every file it contains at login, so an
exe living there would drop khipro.cfg next to itself and Windows would show
an "open with" prompt at each boot.

Usage (from PowerShell):
  powershell -ExecutionPolicy Bypass -File install.ps1             install or update
  powershell -ExecutionPolicy Bypass -File install.ps1 -Uninstall  remove everything
#>
param(
  [switch]$Uninstall
)

$ErrorActionPreference = 'Stop'

$Repo        = 'KhiproTeam/khipro-windows-portable'
$InstallDir  = Join-Path $env:LOCALAPPDATA 'Khipro'
$ExePath     = Join-Path $InstallDir 'khipro.exe'
$VersionFile = Join-Path $InstallDir 'version.txt'
$Shortcut    = Join-Path ([Environment]::GetFolderPath('Startup')) 'Khipro.lnk'

# Latest stable release tag via GitHub's web redirect, not api.github.com:
# the API allows only 60 unauthenticated requests per hour per IP, which
# shared office networks routinely exhaust ("API rate limit exceeded" at
# install time). The first hop of releases/latest/download/<asset> answers
# 302 with the tag baked into its Location URL (.../releases/download/<tag>/).
function Get-LatestReleaseTag {
  param(
    [Parameter(Mandatory)][string]$Repo,
    [string]$Asset = 'khipro.exe'
  )
  try {
    Invoke-WebRequest -Uri "https://github.com/$Repo/releases/latest/download/$Asset" `
      -Method Head -MaximumRedirection 0 -UseBasicParsing `
      -Headers @{ 'User-Agent' = 'khipro-installer' } -ErrorAction Stop | Out-Null
    throw "GitHub did not redirect the latest-release probe for $Asset."
  } catch {
    $response = $_.Exception.Response
    if (-not $response) { throw }
    $location = "$($response.Headers['Location'])"
    if (-not $location -and $response.Headers.Location) {
      $location = $response.Headers.Location.AbsoluteUri
    }
    if (-not $location) {
      $status = 0
      try { $status = [int]$response.StatusCode } catch { }
      if ($status -eq 404) { throw "GitHub returned 404 - no published release found for $Repo." }
      throw "GitHub's latest-release redirect carries no Location header."
    }
    if ($location -match '/releases/download/([^/]+)/') { return $Matches[1] }
    throw "Could not resolve the latest release tag from '$location'."
  }
}

if ($Uninstall) {
  Stop-Process -Name khipro -Force -ErrorAction SilentlyContinue
  Remove-Item $Shortcut, $VersionFile -Force -ErrorAction SilentlyContinue
  if (Test-Path $InstallDir) { Remove-Item $InstallDir -Recurse -Force }
  Write-Host 'Khipro removed (startup shortcut, exe, config).'
  return
}

# Latest release and its khipro.exe asset.
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$tag = Get-LatestReleaseTag -Repo $Repo

# Already up to date?
if ((Test-Path $ExePath) -and (Test-Path $VersionFile) -and `
    ((Get-Content $VersionFile -Raw).Trim() -eq $tag)) {
  Write-Host "Khipro $tag is already installed - nothing to do."
  if (-not (Get-Process -Name khipro -ErrorAction SilentlyContinue)) {
    Start-Process -FilePath $ExePath -WorkingDirectory $InstallDir
  }
  return
}

# Stop a running instance so the exe is not locked.
$running = [bool](Get-Process -Name khipro -ErrorAction SilentlyContinue)
if ($running) {
  Stop-Process -Name khipro -Force
  for ($i = 0; $i -lt 25 -and (Get-Process -Name khipro -ErrorAction SilentlyContinue); $i++) {
    Start-Sleep -Milliseconds 200
  }
}

# Download to a temp name and swap in; khipro.cfg is left untouched.
New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null
try {
  Invoke-WebRequest -Uri "https://github.com/$Repo/releases/download/$tag/khipro.exe" `
    -OutFile "$ExePath.tmp" -Headers @{ 'User-Agent' = 'khipro-installer' } -UseBasicParsing
} catch {
  if ([int]$_.Exception.Response.StatusCode -eq 404) {
    throw "khipro.exe is missing from release $tag."
  }
  throw
}
Move-Item -Force "$ExePath.tmp" $ExePath
Unblock-File $ExePath
Set-Content -Path $VersionFile -Value $tag -NoNewline

# Startup shortcut -> installed exe, so khipro.cfg never lands in Startup.
$shell = New-Object -ComObject WScript.Shell
$sc = $shell.CreateShortcut($Shortcut)
$sc.TargetPath       = $ExePath
$sc.WorkingDirectory = $InstallDir
$sc.Description      = 'Khipro - Compositional Bangla Layouts'
$sc.Save()

Start-Process -FilePath $ExePath -WorkingDirectory $InstallDir
Write-Host "Khipro $tag installed to $InstallDir and set to start at login."
