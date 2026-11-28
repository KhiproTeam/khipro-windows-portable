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

if ($Uninstall) {
  Stop-Process -Name khipro -Force -ErrorAction SilentlyContinue
  Remove-Item $Shortcut, $VersionFile -Force -ErrorAction SilentlyContinue
  if (Test-Path $InstallDir) { Remove-Item $InstallDir -Recurse -Force }
  Write-Host 'Khipro removed (startup shortcut, exe, config).'
  return
}

# Latest release and its khipro.exe asset.
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$release = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases/latest" `
  -Headers @{ 'User-Agent' = 'khipro-installer' }
$asset = $release.assets | Where-Object name -eq 'khipro.exe' | Select-Object -First 1
if (-not $asset) { throw "khipro.exe is missing from release $($release.tag_name)." }

# Already up to date?
if ((Test-Path $ExePath) -and (Test-Path $VersionFile) -and `
    ((Get-Content $VersionFile -Raw).Trim() -eq $release.tag_name)) {
  Write-Host "Khipro $($release.tag_name) is already installed - nothing to do."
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
Invoke-WebRequest -Uri $asset.browser_download_url -OutFile "$ExePath.tmp" `
  -Headers @{ 'User-Agent' = 'khipro-installer' } -UseBasicParsing
Move-Item -Force "$ExePath.tmp" $ExePath
Unblock-File $ExePath
Set-Content -Path $VersionFile -Value $release.tag_name -NoNewline

# Startup shortcut -> installed exe, so khipro.cfg never lands in Startup.
$shell = New-Object -ComObject WScript.Shell
$sc = $shell.CreateShortcut($Shortcut)
$sc.TargetPath       = $ExePath
$sc.WorkingDirectory = $InstallDir
$sc.Description      = 'Khipro - Compositional Bangla Layouts'
$sc.Save()

Start-Process -FilePath $ExePath -WorkingDirectory $InstallDir
Write-Host "Khipro $($release.tag_name) installed to $InstallDir and set to start at login."
