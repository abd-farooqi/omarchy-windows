<#
.SYNOPSIS
    Automated Omarchy-on-Windows installer (GlazeWM + Zebar + AutoHotkey v2 + Flow Launcher + WezTerm + Starship + Zoxide).
.DESCRIPTION
    Installs required apps via winget, installs JetBrainsMono Nerd Font, backs up existing configs,
    deploys templatized configs for the current Windows user, sets up login autostart, and launches the environment.
.EXAMPLE
    .\install.ps1
    .\install.ps1 -SkipApps
    .\install.ps1 -SkipFont -NoStart
#>
[CmdletBinding()]
param(
    [switch]$SkipApps,
    [switch]$SkipFont,
    [switch]$NoStartup,
    [switch]$NoStart,
    [string]$RepoSlug = "abd-farooqi/omarchy-windows"
)

$ErrorActionPreference = 'Stop'

function Write-Step([string]$Msg) {
    Write-Host "`n==> $Msg" -ForegroundColor Cyan
}

function Write-Info([string]$Msg) {
    Write-Host "    $Msg" -ForegroundColor Gray
}

function Write-Ok([string]$Msg) {
    Write-Host "    [OK] $Msg" -ForegroundColor Green
}

function Write-Warn([string]$Msg) {
    Write-Host "    [WARN] $Msg" -ForegroundColor Yellow
}

# Support remote execution via: irm https://raw.githubusercontent.com/<user>/<repo>/main/install.ps1 | iex
$scriptDir = $PSScriptRoot
$tempExtract = $null
if (-not $scriptDir -or -not (Test-Path (Join-Path $scriptDir "configs"))) {
    if (-not $RepoSlug) { $RepoSlug = $env:OMARCHY_WIN_REPO }
    if (-not $RepoSlug) {
        throw "Could not find local 'configs' folder and no -RepoSlug was provided. Clone the repo or pass -RepoSlug '<user>/<repo>'."
    }
    Write-Step "Downloading Omarchy-Windows bundle ($RepoSlug)..."
    $tempExtract = Join-Path $env:TEMP ("omarchy-windows-" + [Guid]::NewGuid().ToString("N"))
    $zipPath = "$tempExtract.zip"
    New-Item -ItemType Directory -Force -Path $tempExtract | Out-Null
    Invoke-WebRequest -Uri "https://github.com/$RepoSlug/archive/refs/heads/main.zip" -OutFile $zipPath -UseBasicParsing
    Expand-Archive -Path $zipPath -DestinationPath $tempExtract -Force
    Remove-Item $zipPath -Force -ErrorAction SilentlyContinue
    $extracted = Get-ChildItem $tempExtract -Directory | Select-Object -First 1
    $scriptDir = $extracted.FullName
}

$configsRoot = Join-Path $scriptDir "configs"
if (-not (Test-Path $configsRoot)) {
    throw "Missing configs directory at: $configsRoot"
}

Write-Host ""
Write-Host "====================================================" -ForegroundColor Magenta
Write-Host "         Omarchy on Windows - Automated Setup       " -ForegroundColor Magenta
Write-Host "====================================================" -ForegroundColor Magenta

# 1. Stop running processes cleanly before updating configs
Write-Step "Stopping running GlazeWM / Zebar / AutoHotkey instances (if any)"
foreach ($proc in @("glazewm", "glazewm-watcher", "zebar", "AutoHotkey64_UIA", "AutoHotkey64")) {
    Get-Process -Name $proc -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
}

# 2. Install applications via winget
if (-not $SkipApps) {
    Write-Step "Installing required applications via winget"
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        throw "winget is not installed. Please install 'App Installer' from the Microsoft Store and re-run."
    }

    $packages = @(
        @{ Id = "glzr-io.glazewm";              Name = "GlazeWM + Zebar" },
        @{ Id = "AutoHotkey.AutoHotkey";        Name = "AutoHotkey v2" },
        @{ Id = "Flow-Launcher.Flow-Launcher";  Name = "Flow Launcher" },
        @{ Id = "wez.wezterm";                  Name = "WezTerm" },
        @{ Id = "Microsoft.PowerShell";         Name = "PowerShell 7" },
        @{ Id = "Starship.Starship";            Name = "Starship Prompt" },
        @{ Id = "ajeetdsouza.zoxide";           Name = "Zoxide" }
    )

    foreach ($pkg in $packages) {
        Write-Info "Installing $($pkg.Name) ($($pkg.Id))..."
        & winget install --id $pkg.Id --exact --silent --accept-package-agreements --accept-source-agreements --disable-interactivity | Out-Null
        if ($LASTEXITCODE -eq 0 -or $LASTEXITCODE -eq -1978335189) {
            Write-Ok "$($pkg.Name) ready"
        } else {
            Write-Warn "$($pkg.Name) returned exit code $LASTEXITCODE (it may already be installed or require a restart)"
        }
    }
} else {
    Write-Info "Skipping winget app installations (-SkipApps)"
}

# 3. Install JetBrainsMono Nerd Font (per-user, no admin required)
if (-not $SkipFont) {
    Write-Step "Checking JetBrainsMono Nerd Font"
    $userFontsDir = Join-Path $env:LOCALAPPDATA "Microsoft\Windows\Fonts"
    $sysFontsDir = Join-Path $env:WINDIR "Fonts"
    $hasFont = (Get-ChildItem $userFontsDir -Filter "JetBrainsMonoNerdFont*.ttf" -ErrorAction SilentlyContinue) -or
               (Get-ChildItem $sysFontsDir  -Filter "JetBrainsMonoNerdFont*.ttf" -ErrorAction SilentlyContinue)

    if ($hasFont) {
        Write-Ok "JetBrainsMono Nerd Font already installed"
    } else {
        try {
            Write-Info "Downloading JetBrainsMono Nerd Font..."
            $fontTmp = Join-Path $env:TEMP ("jbmono-" + [Guid]::NewGuid().ToString("N"))
            $fontZip = "$fontTmp.zip"
            New-Item -ItemType Directory -Force -Path $fontTmp | Out-Null
            New-Item -ItemType Directory -Force -Path $userFontsDir | Out-Null
            Invoke-WebRequest -Uri "https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.zip" -OutFile $fontZip -UseBasicParsing
            Expand-Archive -Path $fontZip -DestinationPath $fontTmp -Force
            $regPath = "HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts"
            Get-ChildItem $fontTmp -Filter "JetBrainsMonoNerdFont-*.ttf" | ForEach-Object {
                $destFont = Join-Path $userFontsDir $_.Name
                Copy-Item $_.FullName $destFont -Force
                $fontName = [System.IO.Path]::GetFileNameWithoutExtension($_.Name) + " (TrueType)"
                Set-ItemProperty -Path $regPath -Name $fontName -Value $destFont -ErrorAction SilentlyContinue
            }
            Remove-Item $fontZip, $fontTmp -Recurse -Force -ErrorAction SilentlyContinue
            Write-Ok "JetBrainsMono Nerd Font installed"
        } catch {
            Write-Warn "Could not auto-install JetBrainsMono Nerd Font: $_"
        }
    }
}

# 4. Backup existing configs
$timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
$backupRoot = Join-Path $env:USERPROFILE ".omarchy-windows-backup\$timestamp"
Write-Step "Backing up existing configs to $backupRoot"

function Backup-IfExists([string]$Path, [string]$RelName) {
    if (Test-Path $Path) {
        $dest = Join-Path $backupRoot $RelName
        New-Item -ItemType Directory -Force -Path (Split-Path $dest -Parent) | Out-Null
        Copy-Item $Path $dest -Recurse -Force
        Write-Info "Backed up $Path"
    }
}

Backup-IfExists "$env:USERPROFILE\.glzr\glazewm\config.yaml" "glazewm\config.yaml"
Backup-IfExists "$env:USERPROFILE\.glzr\glazewm\omarchy-keys.ahk" "glazewm\omarchy-keys.ahk"
Backup-IfExists "$env:USERPROFILE\.glzr\zebar\settings.json" "zebar\settings.json"
Backup-IfExists "$env:USERPROFILE\.glzr\zebar\omarchy-bar" "zebar\omarchy-bar"
Backup-IfExists "$env:USERPROFILE\.wezterm.lua" "wezterm\.wezterm.lua"
Backup-IfExists "$env:USERPROFILE\.config\starship.toml" "starship\starship.toml"
Backup-IfExists "$env:USERPROFILE\Documents\PowerShell\Microsoft.PowerShell_profile.ps1" "powershell\Microsoft.PowerShell_profile.ps1"
Backup-IfExists "$env:APPDATA\FlowLauncher\Settings\Settings.json" "flow-launcher\Settings.json"

# 5. Deploy configs with user-path interpolation
Write-Step "Deploying Omarchy-Windows configuration files"
$userProfile = $env:USERPROFILE
$userProfileEscaped = $userProfile.Replace('\', '\\')

function Copy-TemplatedFile([string]$Src, [string]$Dst) {
    New-Item -ItemType Directory -Force -Path (Split-Path $Dst -Parent) | Out-Null
    $content = Get-Content $Src -Raw
    $content = $content.Replace('{{USERPROFILE_ESCAPED}}', $userProfileEscaped).Replace('{{USERPROFILE}}', $userProfile)
    Set-Content -Path $Dst -Value $content -NoNewline -Encoding UTF8
}

# GlazeWM
Copy-TemplatedFile "$configsRoot\glazewm\config.yaml" "$userProfile\.glzr\glazewm\config.yaml"
Copy-TemplatedFile "$configsRoot\glazewm\omarchy-keys.ahk" "$userProfile\.glzr\glazewm\omarchy-keys.ahk"
Write-Ok "GlazeWM + omarchy-keys.ahk deployed"

# Zebar
Copy-TemplatedFile "$configsRoot\zebar\settings.json" "$userProfile\.glzr\zebar\settings.json"
$zebarDest = "$userProfile\.glzr\zebar\omarchy-bar"
New-Item -ItemType Directory -Force -Path $zebarDest | Out-Null
Get-ChildItem "$configsRoot\zebar\omarchy-bar" -File | ForEach-Object {
    $dst = Join-Path $zebarDest $_.Name
    if ($_.Extension -in '.html', '.js', '.css', '.json', '.ahk') {
        Copy-TemplatedFile $_.FullName $dst
    } else {
        Copy-Item $_.FullName $dst -Force
    }
}
Write-Ok "Zebar settings + omarchy-bar deployed"

# WezTerm, Starship, PowerShell profile
Copy-TemplatedFile "$configsRoot\wezterm\.wezterm.lua" "$userProfile\.wezterm.lua"
Copy-TemplatedFile "$configsRoot\starship\starship.toml" "$userProfile\.config\starship.toml"
Copy-TemplatedFile "$configsRoot\powershell\Microsoft.PowerShell_profile.ps1" "$userProfile\Documents\PowerShell\Microsoft.PowerShell_profile.ps1"
Write-Ok "WezTerm, Starship, and PowerShell 7 profile deployed"

# Flow Launcher
$flowSettingsDst = "$env:APPDATA\FlowLauncher\Settings\Settings.json"
Copy-TemplatedFile "$configsRoot\flow-launcher\Settings.json" $flowSettingsDst
Write-Ok "Flow Launcher settings deployed"

# 6. Configure Startup shortcut for GlazeWM
if (-not $NoStartup) {
    Write-Step "Configuring login autostart"
    $glazeExe = "C:\Program Files\glzr.io\GlazeWM\glazewm.exe"
    if (Test-Path $glazeExe) {
        $startupDir = "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup"
        $lnkPath = Join-Path $startupDir "GlazeWM.lnk"
        $wsh = New-Object -ComObject WScript.Shell
        $sc = $wsh.CreateShortcut($lnkPath)
        $sc.TargetPath = $glazeExe
        $sc.WorkingDirectory = Split-Path $glazeExe -Parent
        $sc.Description = "Start GlazeWM (Omarchy on Windows)"
        $sc.Save()
        Write-Ok "Created Startup shortcut: $lnkPath"
    } else {
        Write-Warn "GlazeWM executable not found at $glazeExe; skipping Startup shortcut."
    }
}

# 7. Launch GlazeWM (which automatically starts omarchy-keys.ahk + Zebar) & Flow Launcher
if (-not $NoStart) {
    Write-Step "Starting GlazeWM, Zebar, AutoHotkey, and Flow Launcher"
    $glazeExe = "C:\Program Files\glzr.io\GlazeWM\glazewm.exe"
    if (Test-Path $glazeExe) {
        Start-Process -FilePath $glazeExe
        Write-Ok "Launched GlazeWM"
    }
    $flowExe = Get-ChildItem "$env:LOCALAPPDATA\FlowLauncher\app-*\Flow.Launcher.exe" -ErrorAction SilentlyContinue |
               Sort-Object FullName -Descending | Select-Object -First 1
    if ($flowExe -and -not (Get-Process -Name "Flow.Launcher" -ErrorAction SilentlyContinue)) {
        Start-Process -FilePath $flowExe.FullName
        Write-Ok "Launched Flow Launcher"
    }
}

# Cleanup temporary download if used
if ($tempExtract -and (Test-Path $tempExtract)) {
    Remove-Item $tempExtract -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ""
Write-Host "====================================================" -ForegroundColor Green
Write-Host "  Omarchy on Windows installed successfully!        " -ForegroundColor Green
Write-Host "  Backup saved at: $backupRoot" -ForegroundColor Gray
Write-Host "  Emergency exit / restore taskbar: Win + Shift + E " -ForegroundColor Yellow
Write-Host "====================================================" -ForegroundColor Green
