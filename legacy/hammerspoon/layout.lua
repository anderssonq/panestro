-- Pure layout math: no Hammerspoon calls, so it runs in any Lua.
-- A spec is { minW, minH, idealW, idealH, weight, alone }. alone: wants a full-height column.
local M = {}
local unpack = table.unpack or unpack -- Hammerspoon has Lua 5.4, nvim has LuaJIT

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
-- `accept(rows)` can refuse a split; without it every split counts.
local function search(frame, specs, gap, accept)
	local best, bestScore
	local function consider(rows)
		if accept and not accept(rows) then
			return
		end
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
	if #specs > MAX_SEARCH then
		for count = 1, #specs do
			consider(evenRows(#specs, count))
		end
	else
		try({}, 1)
	end
	return best
end

-- Same search with x and y exchanged, so each "row" is a column. `alone`: index -> true.
local function columns(frame, specs, gap, max, alone)
	local turned = {}
	for i, s in ipairs(specs) do
		turned[i] = { minW = s.minH, minH = s.minW, idealW = s.idealH, idealH = s.idealW, weight = s.weight }
	end
	local rects = search({ x = frame.y, y = frame.x, w = frame.h, h = frame.w }, turned, gap, function(cols)
		if max and #cols > max then
			return false
		end
		for _, col in ipairs(cols) do
			for i = col[1], col[2] do
				if alone[i] and col[1] ~= col[2] then
					return false
				end
			end
		end
		return true
	end)
	for i, r in ipairs(rects or {}) do
		rects[i] = { x = r.y, y = r.x, w = r.h, h = r.w }
	end
	return rects
end

-- Gives a column of its own to as many `alone` windows as fit, the first ones before the others.
local function columnsByPriority(frame, specs, gap, max)
	local alone, list = {}, {}
	for i, s in ipairs(specs) do
		if s.alone then
			list[#list + 1], alone[i] = i, true
		end
	end
	for k = #list, 1, -1 do
		local rects = columns(frame, specs, gap, max, alone)
		if rects then
			return rects
		end
		alone[list[k]] = nil
	end
end

-- The first window gets `ratio` of the long side of the frame, the others share the rest.
local function mainAndRest(frame, specs, gap, ratio)
	local wide = frame.w >= frame.h
	local a = { x = frame.x, y = frame.y, w = frame.w, h = frame.h }
	local b = { x = frame.x, y = frame.y, w = frame.w, h = frame.h }
	local pos, size = wide and "x" or "y", wide and "w" or "h"
	a[size] = (frame[size] - gap) * ratio + gap -- both parts include the gap between them
	b[pos], b[size] = frame[pos] + a[size] - gap, frame[size] - a[size] + gap
	local others = { unpack(specs, 2) }
	local rects = search(a, { specs[1] }, gap)
	local rest = rects and (columnsByPriority(b, others, gap) or search(b, others, gap))
	if not rest then
		return nil
	end
	for _, r in ipairs(rest) do
		rects[#rects + 1] = r
	end
	return rects
end

-- The grid that the settings ask for; nil if it does not fit. Second result: true when a plain grid
-- is as good, because nothing was asked or this frame has no room for full-height columns.
local function wanted(frame, specs, gap, opts)
	if opts.mode == "main" and #specs > 1 then
		-- The size of the main one gives way before a window leaves: first smaller, then larger.
		for _, range in ipairs({ { 0.3, -0.05 }, { 0.8, 0.05 } }) do
			for ratio = opts.mainRatio, range[1], range[2] do
				local rects = mainAndRest(frame, specs, gap, ratio)
				if rects then
					return rects
				end
			end
		end
		return nil, false
	end
	local max = opts.mode == "columns" and opts.maxColumns or nil
	local rects = columnsByPriority(frame, specs, gap, max)
	local any = false
	for _, s in ipairs(specs) do
		any = any or s.alone
	end
	return rects, not any or max == 1 or frame.w < frame.h
end

-- Rectangles for all the specs, in their order; nil if they do not fit.
-- opts.mode: "auto" (default), "columns" (at most opts.maxColumns) or "main" (opts.mainRatio).
-- opts.strict: nil also when they only fit without the main window or the priority columns.
function M.arrange(frame, specs, gap, opts)
	opts = opts or {}
	if #specs == 0 then
		return {}
	end
	local rects, plain = wanted(frame, specs, gap, opts)
	if rects or (opts.strict and not plain) then
		return rects
	end
	if opts.mode == "columns" then
		return columns(frame, specs, gap, opts.maxColumns, {})
	end
	return search(frame, specs, gap)
end

-- Indexes that fit, and indexes that overflow. The first window always stays.
function M.fit(frame, specs, gap, max, opts)
	local kept, keptSpecs, over = {}, {}, {}
	local strict = { strict = true }
	for key, value in pairs(opts or {}) do
		strict[key] = value
	end
	for i, s in ipairs(specs) do
		keptSpecs[#keptSpecs + 1] = s
		if #kept == 0 or (#keptSpecs <= max and M.arrange(frame, keptSpecs, gap, strict)) then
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
