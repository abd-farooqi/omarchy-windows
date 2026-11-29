local wezterm = require 'wezterm'
local config = wezterm.config_builder()

-- Shell: PowerShell 7 (pwsh)
config.default_prog = { 'pwsh.exe', '-NoLogo' }

-- Appearance (Omarchy-inspired Tokyo Night, minimal chrome for GlazeWM)
config.color_scheme = 'Tokyo Night'
config.font = wezterm.font('JetBrainsMono Nerd Font')
config.font_size = 10.5
config.line_height = 1.1

config.window_decorations = 'RESIZE'
config.hide_tab_bar_if_only_one_tab = true
config.use_fancy_tab_bar = false
config.tab_bar_at_bottom = true
config.window_padding = {
  left = 10,
  right = 10,
  top = 8,
  bottom = 8,
}

-- Snappy, distraction-free behavior
config.audible_bell = 'Disabled'
config.default_cursor_style = 'SteadyBar'
config.cursor_blink_rate = 0
config.scrollback_lines = 10000
config.window_close_confirmation = 'NeverPrompt'

return config
