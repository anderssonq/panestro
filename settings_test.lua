-- Run: nvim -l ~/.hammerspoon/settings_test.lua
-- Tests of the layout modes, settings.lua and motion.lua.
package.path = os.getenv("HOME") .. "/.hammerspoon/?.lua;" .. package.path
local L, S, A = require("layout"), require("settings"), require("motion")
local base = require("config")
local H, V = { x = 0, y = 31, w = 1920, h = 1049 }, { x = 1920, y = -589, w = 1080, h = 1889 }
local function spec(alone)
	return { minW = 400, minH = 300, idealW = 1000, idealH = 900, weight = 1, alone = alone }
end
local function eq(name, got, want)
	assert(got == want, name .. ": got " .. tostring(got) .. ", want " .. tostring(want))
end
local function near(name, got, want)
	assert(math.abs(got - want) < 0.01, name .. ": got " .. tostring(got) .. ", want " .. tostring(want))
end
local function columnsOf(rects)
	local seen, n = {}, 0
	for _, r in ipairs(rects) do
		if not seen[r.x] then
			seen[r.x], n = true, n + 1
		end
	end
	return n
end
local function check(name, frame, rects, count)
	eq(name .. " count", #rects, count)
	for i, a in ipairs(rects) do
		assert(a.x >= frame.x and a.y >= frame.y, name .. " inside")
		assert(a.x + a.w <= frame.x + frame.w + 0.01 and a.y + a.h <= frame.y + frame.h + 0.01, name .. " inside")
		for j = i + 1, #rects do
			local b = rects[j]
			assert(
				a.x + a.w <= b.x + 0.01 or b.x + b.w <= a.x + 0.01 or a.y + a.h <= b.y + 0.01 or b.y + b.h <= a.y + 0.01,
				name .. " overlap"
			)
		end
	end
end

-- A high priority window has a whole column, also in "auto".
for _, mode in ipairs({ "auto", "columns" }) do
	local rects = L.arrange(H, { spec(true), spec(), spec(), spec(), spec() }, 8, { mode = mode, maxColumns = 3 })
	check(mode .. " alone", H, rects, 5)
	near(mode .. " alone height", rects[1].h, 1049 - 16)
	assert(rects[2].h < 600, mode .. ": the others share columns")
end
-- Too many priority windows for the width: the first ones keep their column.
local big = { minW = 560, minH = 400, idealW = 1000, idealH = 900, weight = 1, alone = true }
local crowded = L.arrange(H, { big, big, big, spec() }, 8)
check("crowded", H, crowded, 4)
near("the first one keeps its column", crowded[1].h, 1049 - 16)
-- With real sizes a window leaves before the high priority one loses its column.
local reading = { minW = 800, minH = 480, idealW = 1200, idealH = 900, weight = 1.5, alone = true }
local usual = { minW = 560, minH = 400, idealW = 1000, idealH = 900, weight = 1 }
local function kept(frame, specs, opts)
	local ids, over = L.fit(frame, specs, 8, 6, opts)
	local list = {}
	for i, id in ipairs(ids) do
		list[i] = specs[id]
	end
	return L.arrange(frame, list, 8, opts), #over
end
for _, mode in ipairs({ "auto", "columns", "main" }) do
	local opts = { mode = mode, maxColumns = 3, mainRatio = 0.6 }
	local rects, over = kept(H, { reading, usual, usual, usual }, opts)
	check(mode .. " high with three", H, rects, 3)
	near(mode .. " high keeps its column", rects[1].h, 1049 - 16)
	eq(mode .. " one leaves", over, 1)
end
-- "main" also without priority, and with two high priority windows.
local mainOpts = { mode = "main", mainRatio = 0.6 }
near("main stays", kept(H, { usual, usual, usual, usual }, mainOpts)[1].h, 1049 - 16)
near("main gives way before a window leaves", select(2, kept(H, { usual, reading }, mainOpts)), 0)
for _, ratio in ipairs({ 0.3, 0.4, 0.45, 0.8 }) do -- also when the main one needs more than its part
	local rects, over = kept(H, { reading, usual }, { mode = "main", mainRatio = ratio })
	check("main at " .. ratio, H, rects, 2)
	eq("main at " .. ratio .. " nobody leaves", over, 0)
end
local two = kept(H, { reading, reading }, mainOpts)
near("first of two high", two[1].h, 1049 - 16)
near("second of two high", two[2].h, 1049 - 16)
-- No window leaves for a column that cannot exist: a tall screen, or a limit of one column.
eq("tall screen", select(2, kept(V, { reading, usual, usual }, { mode = "auto" })), 0)
eq("one column", select(2, kept(V, { reading, usual, usual }, { mode = "columns", maxColumns = 1 })), 0)
-- The limit of columns wins, also when there are more priority windows than columns.
for max = 1, 3 do
	local opts = { mode = "columns", maxColumns = max }
	local rects = L.arrange(H, { spec(), spec(), spec() }, 8, opts)
	check("max " .. max, H, rects, 3)
	assert(columnsOf(rects) <= max, "at most " .. max .. " columns")
	rects = L.arrange(H, { spec(true), spec(true), spec(true) }, 8, opts)
	assert(columnsOf(rects) <= max, "at most " .. max .. " columns with priority")
end
-- "main": the first window gets its part of the long side.
for name, f in pairs({ H = H, V = V }) do
	local rects = L.arrange(f, { spec(), spec(), spec() }, 8, { mode = "main", mainRatio = 0.6 })
	check("main " .. name, f, rects, 3)
end
near("main width", L.arrange(H, { spec(), spec() }, 8, { mode = "main", mainRatio = 0.5 })[1].w, (1920 - 24) / 2)
near("main height", L.arrange(V, { spec(), spec() }, 8, { mode = "main", mainRatio = 0.5 })[1].h, (1889 - 24) / 2)
near("main with one window", L.arrange(H, { spec() }, 8, { mode = "main", mainRatio = 0.5 })[1].w, 1920 - 16)

-- Nothing saved: same values as config.lua.
local plain = S.resolve(base, nil)
for _, key in ipairs({ "gap", "maxWindows", "overflow", "layout" }) do
	eq("default " .. key, plain[key], base[key])
end
eq("default app", plain.apps["com.google.Chrome"], base.apps["com.google.Chrome"])
eq("default rank", S.rank(plain, "x"), 2)
-- Saved values win, and config.lua stays as it was.
local custom = S.resolve(base, {
	gap = 20,
	overflow = false,
	animation = { style = "wave", halo = false },
	screens = { A = "columns", B = "nonsense" },
	apps = {
		["a.high"] = { priority = "high", size = "compact" },
		["a.low"] = { priority = "low", ignore = true },
		["com.apple.calculator"] = { ignore = false },
		["org.hammerspoon.Hammerspoon"] = { ignore = false },
	},
})
eq("gap", custom.gap, 20)
eq("overflow", custom.overflow, false)
eq("style", custom.animation.style, "wave")
eq("halo", custom.animation.halo, false)
eq("duration kept", custom.animation.duration, base.animation.duration)
eq("screen layout", S.layoutOptions(custom, "A").mode, "columns")
eq("bad screen layout", S.layoutOptions(custom, "B").mode, base.layout)
eq("size", custom.apps["a.high"], base.sizes.compact)
assert(S.rank(custom, "a.high") > S.rank(custom, "x") and S.rank(custom, "x") > S.rank(custom, "a.low"), "ranks")
eq("ignored", custom.ignore["a.low"], true)
eq("not ignored any more", custom.ignore["com.apple.calculator"], false)
eq("the panel stays out", custom.ignore["org.hammerspoon.Hammerspoon"], true)
eq("base is not changed", base.ignore["com.apple.calculator"], true)
-- Bad input is dropped or limited.
local bad = S.resolve(
	base,
	{ gap = 9999, maxWindows = 0, maxColumns = "3", mainRatio = 0 / 0, animation = 7, apps = { x = 1 } }
)
eq("gap limit", bad.gap, 40)
eq("windows limit", bad.maxWindows, 1)
eq("text is not a number", bad.maxColumns, base.maxColumns)
eq("nan", bad.mainRatio, base.mainRatio)

-- Motion.
for _, style in ipairs({ "smooth", "spring", "wave" }) do
	eq(style .. " start", A.progress(style, 0), 0)
	eq(style .. " end", A.progress(style, 1), 1)
	near(style .. " no jump at the end", A.progress(style, 0.9999), 1)
end
local top = 0
for i = 1, 100 do
	top = math.max(top, A.progress("spring", i / 100))
end
assert(top > 1.01 and top < 1.08, "the spring goes a little past the end: " .. top)
eq("none lasts nothing", A.total("none", 0.35, 5), 0)
near("wave lasts longer", A.total("wave", 0.3, 3), 0.42)
eq("between", A.between({ x = 0, y = 0, w = 100, h = 100 }, { x = 10, y = 0, w = 200, h = 100 }, 0.5).w, 150)
print("settings ok")
