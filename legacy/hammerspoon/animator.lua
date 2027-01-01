-- Owns: sliding windows to their place, and the light around a new one or where one left. The curves are in motion.lua.
local motion = require("motion")
local M = {}

-- Measured: a move takes about 1 ms and a resize 1 to 40 ms, it depends on the app. So every window
-- moves in every frame, and the resizes take turns inside the time budget of the frame.
local BUDGET = 0.012 -- seconds of resizes for each frame
local SLOW = 0.05 -- seconds for one resize; above this the app gets its final size at once and only slides

local moving = {} -- window id -> { win, from, to, start, duration, style, resized, slow }
local glows = {} -- canvas -> timer, referenced so that Lua does not collect them
local now = hs.timer.secondsSinceEpoch

local function blue(alpha)
	return { red = 0.49, green = 0.75, blue = 1, alpha = alpha }
end

local function reduceMotion()
	return hs.screen.accessibilitySettings().ReduceMotion
end

local function set(win, rect)
	return pcall(win.setFrame, win, hs.geometry.rect(rect), 0)
end

-- Resizes `m` and remembers a slow app. False when the window is gone.
local function resize(m, rect)
	local before = now()
	local ok = pcall(m.win.setSize, m.win, hs.geometry.size(rect.w, rect.h))
	if now() - before > SLOW then
		m.slow = true
		ok = pcall(m.win.setSize, m.win, hs.geometry.size(m.to.w, m.to.h))
	end
	return ok
end

local function step()
	local grabbed = next(hs.mouse.getButtons()) ~= nil -- end now: do not fight with the hand of the user
	local turns = {}
	for id, m in pairs(moving) do
		local t = (now() - m.start) / m.duration
		if grabbed or t >= 1 then
			moving[id] = nil
			set(m.win, m.to)
		elseif t > 0 then
			local rect = motion.between(m.from, m.to, motion.progress(m.style, t))
			if not pcall(m.win.setTopLeft, m.win, hs.geometry.point(rect.x, rect.y)) then
				moving[id] = nil -- closed in the middle
			elseif not m.slow then
				turns[#turns + 1] = { id = id, m = m, rect = rect }
			end
		end
	end
	table.sort(turns, function(a, b)
		return a.m.resized < b.m.resized -- the one that waits longest goes first
	end)
	local started = now()
	for _, turn in ipairs(turns) do
		if now() - started > BUDGET then
			break
		end
		turn.m.resized = now()
		if not resize(turn.m, turn.rect) then
			moving[turn.id] = nil
		end
	end
	if not next(moving) then
		M.timer:stop()
	end
end
M.timer = hs.timer.new(1 / 60, step, true)

-- Moves each window to its rectangle. Returns the seconds that it takes.
function M.run(wins, rects, animation)
	local style = reduceMotion() and "none" or animation.style
	local count = 0
	for i, win in ipairs(wins) do
		local from, to = win:frame(), motion.between(rects[i], rects[i], 1)
		moving[win:id()] = nil
		if style == "none" then
			set(win, to)
		elseif not motion.near(from, to, 2) then
			count = count + 1
			M.timer:start()
			moving[win:id()] = {
				win = win,
				from = from,
				to = to,
				start = now() + motion.delay(style, count),
				duration = animation.duration,
				style = style,
				resized = count, -- time of the last resize; small numbers keep the first turns in order
			}
		end
	end
	return motion.total(style, animation.duration, count)
end

function M.active()
	return next(moving) ~= nil
end

-- Puts every window in its final place now.
function M.finish()
	M.timer:stop()
	for id, m in pairs(moving) do
		moving[id] = nil
		set(m.win, m.to)
	end
end

-- Shows `canvas` over the windows for `seconds`, then fades it out. It does not take clicks.
-- With Reduce Motion it appears and goes with no fade.
local function flash(canvas, seconds)
	local still = reduceMotion()
	canvas:level(hs.canvas.windowLevels.overlay)
	canvas:show(still and 0 or 0.12)
	glows[canvas] = hs.timer.doAfter(seconds, function()
		glows[canvas] = nil
		canvas:delete(still and 0 or 0.5)
	end)
end

-- A soft border that fades out around `rect`.
function M.glow(rect)
	local pad = 6
	local canvas = hs.canvas.new({ x = rect.x - pad, y = rect.y - pad, w = rect.w + 2 * pad, h = rect.h + 2 * pad })
	if not canvas then
		return
	end
	for i, width in ipairs({ 10, 6, 2.5 }) do
		canvas[i] = {
			type = "rectangle",
			action = "stroke",
			frame = { x = pad, y = pad, w = rect.w, h = rect.h },
			roundedRectRadii = { xRadius = 12, yRadius = 12 },
			strokeWidth = width,
			strokeColor = blue(({ 0.15, 0.3, 0.95 })[i]),
		}
	end
	flash(canvas, 0.45)
end

-- Light on the "left" or "right" edge of `frame`, with the icon of the app that left through it.
function M.edgeGlow(frame, side, icon)
	local w, size, right = 150, 56, side == "right"
	local canvas = hs.canvas.new({ x = right and frame.x + frame.w - w or frame.x, y = frame.y, w = w, h = frame.h })
	if not canvas then
		return
	end
	canvas[1] = {
		type = "rectangle",
		action = "fill",
		fillGradient = "linear",
		fillGradientColors = right and { blue(0), blue(0.65) } or { blue(0.65), blue(0) },
	}
	canvas[2] = {
		type = "rectangle",
		action = "fill",
		frame = { x = right and w - 5 or 0, y = 0, w = 5, h = frame.h },
		fillColor = blue(1),
	}
	if icon then
		canvas[3] = {
			type = "image",
			image = icon,
			frame = { x = right and w - size - 20 or 20, y = (frame.h - size) / 2, w = size, h = size },
		}
	end
	flash(canvas, 1.2)
end

return M
