-- Pure layout math: no Hammerspoon calls, so it runs in any Lua.
-- A spec is { minW, minH, idealW, idealH, weight }.
local M = {}

-- Splits `total` by weight, but never gives an item less than its minimum.
-- Returns nil when the minimums do not fit.
function M.split(total, mins, weights)
	local n, sumMin = #mins, 0
	for i = 1, n do
		sumMin = sumMin + mins[i]
	end
	if sumMin > total then
		return nil
	end
	local out, free, left = {}, {}, total
	for i = 1, n do
		free[i] = true
	end
	while true do
		local sumW, changed = 0, false
		for i = 1, n do
			if free[i] then
				sumW = sumW + weights[i]
			end
		end
		if sumW == 0 then
			break
		end
		local share = left / sumW
		for i = 1, n do
			if free[i] and share * weights[i] < mins[i] then
				out[i], free[i], changed = mins[i], false, true
				left = left - mins[i]
			end
		end
		if not changed then
			for i = 1, n do
				if free[i] then
					out[i] = share * weights[i]
				end
			end
			break
		end
	end
	return out
end

local function place(frame, specs, rows, gap)
	local rowMin, rowWeight = {}, {}
	for r, row in ipairs(rows) do
		local h, w = 0, 0
		for i = row[1], row[2] do
			h, w = math.max(h, specs[i].minH), math.max(w, specs[i].weight)
		end
		rowMin[r], rowWeight[r] = h, w
	end
	local heights = M.split(frame.h - gap * (#rows + 1), rowMin, rowWeight)
	if not heights then
		return nil
	end

	local rects, score, y = {}, 0, frame.y + gap
	for r, row in ipairs(rows) do
		local mins, weights = {}, {}
		for i = row[1], row[2] do
			mins[#mins + 1], weights[#weights + 1] = specs[i].minW, specs[i].weight
		end
		local widths = M.split(frame.w - gap * (#mins + 1), mins, weights)
		if not widths then
			return nil
		end
		local x = frame.x + gap
		for k, w in ipairs(widths) do
			local s = specs[row[1] + k - 1]
			rects[#rects + 1] = { x = x, y = y, w = w, h = heights[r] }
			score = score + s.weight * math.min(1, w / s.idealW) * math.min(1, heights[r] / s.idealH)
			x = x + w + gap
		end
		y = y + heights[r] + gap
	end
	return rects, score
end

-- Above this many windows only even grids are tried: all the row splits are 2^(n-1).
local MAX_SEARCH = 10

local function evenRows(n, count)
	local rows, from = {}, 1
	for r = 1, count do
		local size = math.floor(n / count) + (r <= n % count and 1 or 0)
		rows[r] = { from, from + size - 1 }
		from = from + size
	end
	return rows
end

-- Best arrangement in rows of all the specs, in their order; nil if they do not fit.
function M.arrange(frame, specs, gap)
	local best, bestScore
	local function consider(rows)
		local rects, score = place(frame, specs, rows, gap)
		if rects and (not bestScore or score > bestScore + 1e-6) then
			best, bestScore = rects, score
		end
	end
	local function try(rows, from)
		if from > #specs then
			return consider(rows)
		end
		for to = #specs, from, -1 do
			rows[#rows + 1] = { from, to }
			try(rows, to + 1)
			rows[#rows] = nil
		end
	end
	if #specs == 0 then
		return {}
	end
	if #specs > MAX_SEARCH then
		for count = 1, #specs do
			consider(evenRows(#specs, count))
		end
	else
		try({}, 1)
	end
	return best
end

-- Indexes that fit, and indexes that overflow. The first window always stays.
function M.fit(frame, specs, gap, max)
	local kept, keptSpecs, over = {}, {}, {}
	for i, s in ipairs(specs) do
		keptSpecs[#keptSpecs + 1] = s
		if #kept == 0 or (#keptSpecs <= max and M.arrange(frame, keptSpecs, gap)) then
			kept[#kept + 1] = i
		else
			keptSpecs[#keptSpecs] = nil
			over[#over + 1] = i
		end
	end
	return kept, over
end

-- Largest strip of `frame` that no obstacle touches. Returns the whole frame when less than
-- `minShare` of it would be left: then covering the obstacle is better than unusable windows.
function M.freeArea(frame, obstacles, minShare)
	local area = { x = frame.x, y = frame.y, w = frame.w, h = frame.h }
	for _, o in ipairs(obstacles) do
		local left, top = math.max(area.x, o.x), math.max(area.y, o.y)
		local right = math.min(area.x + area.w, o.x + o.w)
		local bottom = math.min(area.y + area.h, o.y + o.h)
		if right > left and bottom > top then
			local best
			for _, s in ipairs({
				{ x = area.x, y = area.y, w = left - area.x, h = area.h },
				{ x = right, y = area.y, w = area.x + area.w - right, h = area.h },
				{ x = area.x, y = area.y, w = area.w, h = top - area.y },
				{ x = area.x, y = bottom, w = area.w, h = area.y + area.h - bottom },
			}) do
				if not best or s.w * s.h > best.w * best.h then
					best = s
				end
			end
			area = best
		end
	end
	if area.w * area.h < minShare * frame.w * frame.h then
		return { x = frame.x, y = frame.y, w = frame.w, h = frame.h }
	end
	return area
end

return M
