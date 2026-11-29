# Omarchy on Windows

Automated, app-like installer and backup for my **Omarchy-inspired Windows 11** desktop setup (Tokyo Night palette, Hyprland/Omarchy keybindings, custom top bar with popups, and terminal workflow).

## What's Included

| Component | Tool | Config |
| :--- | :--- | :--- |
| **Tiling Window Manager** | [GlazeWM](https://github.com/glzr-io/glazewm) | `configs/glazewm/config.yaml` (0px gaps, Tokyo Night borders, per-monitor workspaces 1â€“10 + scratchpad) |
| **Omarchy Keybindings & Dwindle** | [AutoHotkey v2 (UIA)](https://www.autohotkey.com/) | `configs/glazewm/omarchy-keys.ahk` (<1ms WebSocket IPC, dwindle auto-tiling, native maximize suppression, taskbar hiding) |
| **Top Status Bar & Popups** | [Zebar](https://github.com/glzr-io/zebar) | `configs/zebar/omarchy-bar/` (audio, calendar, control center, power menu) |
| **App Launcher** | [Flow Launcher](https://www.flowlauncher.com/) | `configs/flow-launcher/Settings.json` (Nord Darker theme, `Win + Space` via AHK) |
| **Terminal** | [WezTerm](https://wezfurlong.org/wezterm/) | `configs/wezterm/.wezterm.lua` (PowerShell 7, Tokyo Night, JetBrainsMono Nerd Font) |
| **Prompt & Navigation** | [Starship](https://starship.rs/) + [Zoxide](https://github.com/ajeetdsouza/zoxide) | `configs/starship/starship.toml`, `configs/powershell/Microsoft.PowerShell_profile.ps1` |

---

## Automated Install

### Option 1: One-Command Remote Install (No Git Required)
Open PowerShell on any fresh Windows 11 machine and run:
```powershell
irm https://raw.githubusercontent.com/abd-farooqi/omarchy-windows/main/install.ps1 | iex
```

### Option 2: Double-Click (Like Installing an App)
1. Download or clone this repository.
2. Double-click **`install.cmd`**.

It automatically:
- Installs all required apps via `winget`
- Installs **JetBrainsMono Nerd Font** (per-user, no admin required)
- Backs up your existing configs to `%USERPROFILE%\.omarchy-windows-backup\<timestamp>`
- Deploys all configs with your Windows user path automatically interpolated
- Adds GlazeWM to Windows Startup and launches the environment

### Option 3: PowerShell Flags
```powershell
# Full install
.\install.ps1

# Only re-apply configs (skip winget app installs)
.\install.ps1 -SkipApps

# Install configs without starting GlazeWM immediately
.\install.ps1 -NoStart
```

---

## Keybindings Cheat Sheet (`Win` = `Super`)

| Shortcut | Action |
| :--- | :--- |
| `Win + Enter` | Open WezTerm |
| `Win + Space` | Open Flow Launcher |
| `Win + W` / `Win + Q` | Close focused window |
| `Win + Arrows` | Focus window in direction |
| `Win + Shift + Arrows` | Move/swap window |
| `Win + 1..9, 0` | Switch workspace 1â€“10 on focused monitor |
| `Win + Shift + 1..9, 0` | Move window to workspace & follow |
| `Win + Shift + Alt + 1..9, 0` | Move window silently to workspace |
| `Win + F` | True borderless fullscreen (covers Zebar) |
| `Win + Alt + F` | Full-width below Zebar |
| `Win + T` | Toggle floating (centered) |
| `Win + O` | Pop window (float & pin on top) |
| `Win + J` | Toggle split direction |
| `Win + S` / `Win + Alt + S` | Toggle scratchpad / send window to scratchpad |
| `Win + R` | Resize mode (`HJKL` / arrows, `Esc`/`Enter` to exit) |
| `Win + Shift + Space` | Toggle Zebar top bar |
| `Win + Shift + B` | Toggle Windows taskbar |
| `Win + Shift + R` | Reload GlazeWM + AHK |
| `Win + Shift + E` | **Emergency exit** (stops GlazeWM/AHK and restores taskbar) |

---

## Uninstall / Restore Stock Windows

Double-click **`uninstall.cmd`** or run:
```powershell
.\uninstall.ps1
# Or also restore your latest backed-up configs:
.\uninstall.ps1 -RestoreLatestBackup
```

---

## Keep This Repo Updated

Whenever you tweak configs on your PC, pull your latest live settings back into this repo (automatically stripping hardcoded user paths):
```powershell
.\sync-from-local.ps1
```
Then commit and push to GitHub.
