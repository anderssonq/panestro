-- Prints the grids of the README demo as JSON, with the real layout.lua and config.lua.
-- Run: python3 docs/film.py
package.path = arg[1] .. "/?.lua;" .. package.path
local layout, config = require("layout"), require("config")
local screen = { x = 0, y = 31, w = 1920, h = 1049 }
local apps = {
	{ "Browser", "com.google.Chrome" },
	{ "Terminal", "com.apple.Terminal" },
	{ "Chat", "net.whatsapp.WhatsApp" },
	{ "Notes", "com.apple.Notes" },
	{ "Editor", "com.microsoft.VSCode" },
	{ "Reader", "com.apple.Preview" },
}
local steps, specs, names = {}, {}, {}
for _, app in ipairs(apps) do
	specs[#specs + 1], names[#names + 1] = config.apps[app[2]], app[1]
	local kept, over = layout.fit(screen, specs, config.gap, config.maxWindows)
	local function grid(indexes)
		local list, wins = {}, {}
		for i, index in ipairs(indexes) do
			list[i] = specs[index]
		end
		for i, r in ipairs(layout.arrange(screen, list, config.gap)) do
			wins[i] = { name = names[indexes[i]], x = r.x, y = r.y, w = r.w, h = r.h }
		end
		return wins
	end
	steps[#steps + 1] = { here = grid(kept), next = #over > 0 and grid(over) or {} }
end
io.write(vim.json.encode(steps))
