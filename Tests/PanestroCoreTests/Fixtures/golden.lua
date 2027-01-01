-- Writes the answers of the Lua version, which the Swift version must repeat.
-- Run from the root of the repo: nvim -l Tests/PanestroCoreTests/Fixtures/golden.lua
package.path = "./legacy/hammerspoon/?.lua;" .. package.path
local L, A = require("layout"), require("motion")
math.randomseed(20261229)
local pick = function(list)
	return list[math.random(#list)]
end
local frames = {
	{ x = 0, y = 31, w = 1920, h = 1049 },
	{ x = 1920, y = -589, w = 1080, h = 1889 },
	{ x = 0, y = 25, w = 1470, h = 860 },
	{ x = 0, y = 25, w = 3440, h = 1400 },
}
local cases = {}
for i = 1, 900 do
	local n, specs = i % 60 == 0 and 11 + math.random(4) or math.random(7), {}
	for k = 1, n do
		specs[k] = {
			minW = math.random(0, 900),
			minH = math.random(0, 600),
			idealW = math.random(600, 1400),
			idealH = math.random(500, 1000),
			weight = math.random(5, 20) / 10,
			alone = math.random() < 0.25,
		}
		if i % 2 == 0 then -- small ones, so that many windows fit
			specs[k].minW, specs[k].minH = math.random(0, 400), math.random(0, 300)
		end
	end
	local opts = {
		mode = pick({ "auto", "columns", "main" }),
		maxColumns = math.random(4),
		mainRatio = i % 3 == 0 and math.random(30, 80) / 100 or math.random(6, 16) * 5 / 100, -- the panel goes in steps of 5
		strict = math.random() < 0.5,
	}
	local frame, gap, max = pick(frames), math.random(0, 20), math.random(8)
	-- As the app calls it: `strict` in these options would win over the one that `fit` sets.
	local kept, over = L.fit(frame, specs, gap, max, {
		mode = opts.mode,
		maxColumns = opts.maxColumns,
		mainRatio = opts.mainRatio,
	})
	local obstacles = {}
	for k = 1, math.random(0, 3) do
		obstacles[k] = {
			x = frame.x + math.random(-300, 1500),
			y = frame.y + math.random(-300, 900),
			w = math.random(100, 1200),
			h = math.random(100, 1000),
		}
	end
	cases[i] = {
		frame = frame,
		gap = gap,
		max = max,
		specs = specs,
		opts = opts,
		rects = L.arrange(frame, specs, gap, opts), -- missing when they do not fit
		kept = kept,
		over = #over,
		obstacles = obstacles,
		free = L.freeArea(frame, obstacles, 0.25),
	}
end
local motion = {}
for _, style in ipairs({ "smooth", "spring", "wave" }) do
	for t = 0, 20 do
		motion[#motion + 1] = { style = style, t = t / 20, p = A.progress(style, t / 20) }
	end
end
local file = assert(io.open("Tests/PanestroCoreTests/Fixtures/golden.json", "w"))
file:write(vim.json.encode({ cases = cases, motion = motion }))
file:close()
