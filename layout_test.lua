-- Run: nvim -l ~/.hammerspoon/layout_test.lua
package.path = os.getenv("HOME") .. "/.hammerspoon/?.lua;" .. package.path
local L = require("layout")
local H, V = { x = 0, y = 31, w = 1920, h = 1049 }, { x = 1920, y = -589, w = 1080, h = 1889 }
local plain = { minW = 500, minH = 400, idealW = 1000, idealH = 900, weight = 1 }
local wide = { minW = 800, minH = 500, idealW = 1200, idealH = 900, weight = 1.5 }
local function rep(s, n)
	local t = {}
	for i = 1, n do
		t[i] = s
	end
	return t
end
local function shape(rects)
	local rows, last = {}, nil
	for _, r in ipairs(rects) do
		if r.y ~= last then
			rows[#rows + 1] = 0
			last = r.y
		end
		rows[#rows] = rows[#rows] + 1
	end
	return table.concat(rows, "+")
end
local function eq(name, got, want)
	assert(got == want, name .. ": got " .. tostring(got) .. ", want " .. tostring(want))
end
for n, want in pairs({ "1", "2", "3", "2+2" }) do
	eq("H" .. n, shape(L.arrange(H, rep(plain, n), 8)), want)
end
for n, want in pairs({ "1", "1+1", "1+1+1", "2+2" }) do
	eq("V" .. n, shape(L.arrange(V, rep(plain, n), 8)), want)
end
eq("H6", shape(L.arrange(H, rep(plain, 6), 8)), "3+3")
eq("V6", shape(L.arrange(V, rep(plain, 6), 8)), "2+2+2")
local r = L.arrange(H, { wide, plain }, 8)
assert(r[1].w > r[2].w, "the reading app is wider")
for _, f in ipairs({ H, V }) do
	for n = 1, 6 do
		local rs = L.arrange(f, rep(plain, n), 8)
		for i, a in ipairs(rs) do
			assert(a.w >= 500 and a.h >= 400, "minimum size")
			assert(
				a.x >= f.x and a.y >= f.y and a.x + a.w <= f.x + f.w + 0.01 and a.y + a.h <= f.y + f.h + 0.01,
				"inside"
			)
			for j = i + 1, #rs do
				local b = rs[j]
				assert(a.x + a.w <= b.x or b.x + b.w <= a.x or a.y + a.h <= b.y or b.y + b.h <= a.y, "overlap")
			end
		end
	end
end
local kept, over = L.fit(H, rep(wide, 6), 8, 8)
eq("kept", #kept, 4)
eq("over", #over, 2)
eq("one huge window stays", #L.fit(H, { { minW = 9999, minH = 1, idealW = 1, idealH = 1, weight = 1 } }, 8, 8), 1)
local started = os.clock()
local tiny = { minW = 0, minH = 0, idealW = 1000, idealH = 900, weight = 1 }
eq("many windows", #L.arrange(H, rep(tiny, 30), 8), 30)
assert(os.clock() - started < 0.5, "many windows must not freeze")
local free = L.freeArea(H, { { x = 0, y = 31, w = 960, h = 1049 } }, 0.25)
eq("free x", free.x, 960)
eq("free w", free.w, 960)
eq("free h", free.h, 1049)
eq("no obstacle", L.freeArea(H, {}, 0.25).w, 1920)
eq("obstacle elsewhere", L.freeArea(H, { V }, 0.25).w, 1920)
eq("covered screen", L.freeArea(H, { H }, 0.25).w, 1920)
print("layout ok")
