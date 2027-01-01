-- Defaults. The settings panel (ctrl+alt+cmd+S) saves its changes apart and they win over this file.
-- After an edit here, use the menu bar icon -> Reload.
-- minW/minH: smallest comfortable size. When it does not fit, the window goes to another space.
-- idealW/idealH: size from which more room does not help. weight: share of the free room.
local reading = { minW = 800, minH = 480, idealW = 1200, idealH = 900, weight = 1.5 }
local terminal = { minW = 640, minH = 400, idealW = 1100, idealH = 800, weight = 1.2 }
local chat = { minW = 420, minH = 400, idealW = 700, idealH = 800, weight = 0.8 }

return {
	gap = 8,
	layout = "auto", -- "auto", "columns" or "main"; the panel can change it for each screen
	maxColumns = 3, -- only for "columns"
	mainRatio = 0.6, -- only for "main": part of the screen for the first window
	animation = { style = "spring", duration = 0.35, halo = true }, -- style: "none", "smooth", "spring", "wave"
	sizes = { compact = chat, medium = terminal, wide = reading }, -- the sizes that the panel offers
	maxWindows = 6, -- per space
	maxSpaces = 10, -- per screen; no new space is created above this
	overflow = true, -- false: never move windows to other spaces
	idleSeconds = 1, -- hands off the keyboard and mouse before moving a window to another space
	default = { minW = 560, minH = 400, idealW = 1000, idealH = 900, weight = 1 },
	apps = {
		["com.google.Chrome"] = reading,
		["com.apple.Safari"] = reading,
		["md.obsidian"] = reading,
		["com.anthropic.claudefordesktop"] = reading,
		["com.microsoft.VSCode"] = reading,
		["com.apple.Preview"] = reading,
		["dev.herdr.app"] = terminal,
		["com.apple.Terminal"] = terminal,
		["net.whatsapp.WhatsApp"] = chat,
		["com.apple.Notes"] = chat,
	},
	-- Never moved or resized.
	ignore = {
		["com.apple.systempreferences"] = true,
		["com.apple.calculator"] = true,
		["com.apple.QuickTimePlayerX"] = true,
		["org.hammerspoon.Hammerspoon"] = true,
	},
}
