<#
.SYNOPSIS
    Cleanly stops Omarchy-on-Windows, restores the Windows taskbar, and removes login autostart.
.EXAMPLE
    .\uninstall.ps1
    .\uninstall.ps1 -RestoreLatestBackup
#>
[CmdletBinding()]
param(
    [switch]$RestoreLatestBackup
)

$ErrorActionPreference = 'SilentlyContinue'

Write-Host "==> Stopping GlazeWM, Zebar, and AutoHotkey..." -ForegroundColor Cyan
foreach ($proc in @("AutoHotkey64_UIA", "AutoHotkey64", "zebar", "glazewm", "glazewm-watcher")) {
    Get-Process -Name $proc | Stop-Process -Force
}

Write-Host "==> Restoring Windows Taskbar..." -ForegroundColor Cyan
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class TaskbarRestore {
    [DllImport("user32.dll", SetLastError = true)]
    public static extern IntPtr FindWindow(string lpClassName, string lpWindowName);
    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
}
"@
foreach ($cls in @("Shell_TrayWnd", "Shell_SecondaryTrayWnd")) {
    $hwnd = [TaskbarRestore]::FindWindow($cls, $null)
    if ($hwnd -ne [IntPtr]::Zero) {
        [TaskbarRestore]::ShowWindow($hwnd, 5) | Out-Null
    }
}

Write-Host "==> Removing GlazeWM Startup shortcut..." -ForegroundColor Cyan
$lnkPath = "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup\GlazeWM.lnk"
if (Test-Path $lnkPath) {
    Remove-Item $lnkPath -Force
}

if ($RestoreLatestBackup) {
    $backupParent = Join-Path $env:USERPROFILE ".omarchy-windows-backup"
    $latest = Get-ChildItem $backupParent -Directory | Sort-Object Name -Descending | Select-Object -First 1
    if ($latest) {
        Write-Host "==> Restoring backup from $($latest.FullName)..." -ForegroundColor Cyan
        $b = $latest.FullName
        if (Test-Path "$b\glazewm\config.yaml") { Copy-Item "$b\glazewm\config.yaml" "$env:USERPROFILE\.glzr\glazewm\config.yaml" -Force }
        if (Test-Path "$b\glazewm\omarchy-keys.ahk") { Copy-Item "$b\glazewm\omarchy-keys.ahk" "$env:USERPROFILE\.glzr\glazewm\omarchy-keys.ahk" -Force }
        if (Test-Path "$b\zebar\settings.json") { Copy-Item "$b\zebar\settings.json" "$env:USERPROFILE\.glzr\zebar\settings.json" -Force }
        if (Test-Path "$b\wezterm\.wezterm.lua") { Copy-Item "$b\wezterm\.wezterm.lua" "$env:USERPROFILE\.wezterm.lua" -Force }
        if (Test-Path "$b\starship\starship.toml") { Copy-Item "$b\starship\starship.toml" "$env:USERPROFILE\.config\starship.toml" -Force }
        if (Test-Path "$b\powershell\Microsoft.PowerShell_profile.ps1") { Copy-Item "$b\powershell\Microsoft.PowerShell_profile.ps1" "$env:USERPROFILE\Documents\PowerShell\Microsoft.PowerShell_profile.ps1" -Force }
        if (Test-Path "$b\flow-launcher\Settings.json") { Copy-Item "$b\flow-launcher\Settings.json" "$env:APPDATA\FlowLauncher\Settings\Settings.json" -Force }
    } else {
        Write-Host "    No backup found in $backupParent." -ForegroundColor Yellow
    }
}

Write-Host "`n[OK] Restored stock Windows 11 desktop state." -ForegroundColor Green
