<#
.SYNOPSIS
    Pulls your current live Windows Omarchy configs back into this repo (re-templatizing user paths).
.DESCRIPTION
    Run this whenever you tweak GlazeWM, Zebar, AHK, WezTerm, Starship, PowerShell, or Flow Launcher,
    then commit and push to GitHub so your repo always stays in sync.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$repoRoot = $PSScriptRoot
$configsRoot = Join-Path $repoRoot "configs"
$userProfile = $env:USERPROFILE
$userProfileEscaped = $userProfile.Replace('\', '\\')

function Save-Templated([string]$Src, [string]$Dst) {
    if (-not (Test-Path $Src)) {
        Write-Host "  [SKIP] Not found: $Src" -ForegroundColor Yellow
        return
    }
    New-Item -ItemType Directory -Force -Path (Split-Path $Dst -Parent) | Out-Null
    $txt = Get-Content $Src -Raw
    $txt = $txt.Replace($userProfileEscaped, '{{USERPROFILE_ESCAPED}}').Replace($userProfile, '{{USERPROFILE}}')
    Set-Content -Path $Dst -Value $txt -NoNewline -Encoding UTF8
    Write-Host "  [SYNC] $Dst" -ForegroundColor Green
}

Write-Host "==> Syncing live configs into $configsRoot" -ForegroundColor Cyan

Save-Templated "$userProfile\.glzr\glazewm\config.yaml" "$configsRoot\glazewm\config.yaml"
Save-Templated "$userProfile\.glzr\glazewm\omarchy-keys.ahk" "$configsRoot\glazewm\omarchy-keys.ahk"
Save-Templated "$userProfile\.glzr\zebar\settings.json" "$configsRoot\zebar\settings.json"

if (Test-Path "$userProfile\.glzr\zebar\omarchy-bar") {
    Get-ChildItem "$userProfile\.glzr\zebar\omarchy-bar" -File | ForEach-Object {
        $dst = Join-Path "$configsRoot\zebar\omarchy-bar" $_.Name
        if ($_.Extension -in '.html', '.js', '.css', '.json', '.ahk') {
            Save-Templated $_.FullName $dst
        } else {
            Copy-Item $_.FullName $dst -Force
        }
    }
}

Save-Templated "$userProfile\.wezterm.lua" "$configsRoot\wezterm\.wezterm.lua"
Save-Templated "$userProfile\.config\starship.toml" "$configsRoot\starship\starship.toml"
Save-Templated "$userProfile\Documents\PowerShell\Microsoft.PowerShell_profile.ps1" "$configsRoot\powershell\Microsoft.PowerShell_profile.ps1"

$flowSrc = "$env:APPDATA\FlowLauncher\Settings\Settings.json"
if (Test-Path $flowSrc) {
    $flow = Get-Content $flowSrc -Raw | ConvertFrom-Json
    $flow.ActivateTimes = 0
    $flow.WindowLeft = 0
    $flow.WindowTop = 0
    $flow | ConvertTo-Json -Depth 10 | Set-Content -Path "$configsRoot\flow-launcher\Settings.json" -Encoding UTF8
    Write-Host "  [SYNC] $configsRoot\flow-launcher\Settings.json" -ForegroundColor Green
}

Write-Host "`nDone! Run 'git status' to review changes, then commit and push." -ForegroundColor Cyan
