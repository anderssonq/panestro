-- Pure animation math: no Hammerspoon calls, so it runs in any Lua.
local M = {}

local STAGGER = 0.06 -- seconds between one window and the next in "wave"
local DAMPING = 0.72 -- below 1 the spring goes a little past the end and comes back

-- Progress of the movement at `t` (0 to 1). Always 0 at the start and 1 at the end.
function M.progress(style, t)
	if t <= 0 then
		return 0
	elseif t >= 1 then
		return 1
	elseif style == "spring" then
		local w = 9 -- the spring is still (under 0.2 %) at t = 1
		local wd = w * math.sqrt(1 - DAMPING * DAMPING)
		return 1 - math.exp(-DAMPING * w * t) * (math.cos(wd * t) + DAMPING * w / wd * math.sin(wd * t))
	end
	return 1 - (1 - t) ^ 3
end

function M.delay(style, index)
	return style == "wave" and (index - 1) * STAGGER or 0
end

-- Seconds until the last of `count` windows stops.
function M.total(style, duration, count)
	if style == "none" or count == 0 then
		return 0
	end
	return duration + M.delay(style, count)
end

function M.between(from, to, p)
	local out = {}
	for _, k in ipairs({ "x", "y", "w", "h" }) do
		out[k] = math.floor(from[k] + (to[k] - from[k]) * p + 0.5)
	end
	return out
end

function M.near(a, b, tolerance)
	for _, k in ipairs({ "x", "y", "w", "h" }) do
		if math.abs(a[k] - b[k]) > tolerance then
			return false
		end
	end
	return true
end

return M
