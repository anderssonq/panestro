-- Panestro: automatic window grid. Defaults: config.lua. Saved settings: settings.lua, edited in panel.lua.
-- Layout math: layout.lua. Spaces: spacemover.lua. Movement: animator.lua.
require("hs.ipc")
local base = require("config")
local settings = require("settings")
local layout = require("layout")
local mover = require("spacemover")
local animator = require("animator")
local panel = require("panel")

local SAVED = "WindowGrid.settings" -- key in the preferences of Hammerspoon; the old name, to keep what is saved
local config = settings.resolve(base, hs.settings.get(SAVED))

local BUSY_LIMIT = 40 -- seconds; longer than the longest move
local GLOW_LIMIT = 15 -- seconds; a window that waited longer for its glow is not new any more
local MAX_FAILS = 3 -- attempts to move a window before it stays where it is
local EMPTY_SPACE_WINDOWS = 3 -- helper windows that macOS keeps in a space with no apps

local paused, busy, busySince = false, false, 0
local waiting = {} -- space id -> true: a window has to move out, once the user is idle
local order = {} -- space id -> window ids, in grid order
local specs = {} -- window id -> spec, also for windows of spaces that are not visible
local learned = {} -- bundle id -> real minimum size that the app enforces
local floating = {} -- window id -> true: left alone by the user
local fails = {} -- window id -> failed attempts to move it to another space
local placed = {} -- space id -> signature of the windows of its last grid
local generation = {} -- space id -> counter: a newer grid cancels the checks of the older one
local areas = {} -- space id -> part of the screen that the grid may use
local unreachable = {} -- window id -> true: its app refuses the accessibility API
local fresh = {} -- window id -> time when it appeared: its glow is still to come
local lastRaw

local function specFor(bundle, frame)
	local size, real = config.apps[bundle] or config.default, learned[bundle] or { w = 0, h = 0 }
	local rank = settings.rank(config, bundle)
	return {
		minW = math.min(math.max(size.minW, real.w), frame.w - 2 * config.gap),
		minH = math.min(math.max(size.minH, real.h), frame.h - 2 * config.gap),
		idealW = size.idealW,
		idealH = size.idealH,
		weight = size.weight,
		alone = rank == settings.HIGH, -- a column of its own
		rank = rank,
		bundle = bundle,
		frame = frame, -- of the screen, to make the spec again when the settings change
	}
end

-- High priority first; the same priority keeps its order.
local function sortByRank(ids)
	local position = {}
	for i, id in ipairs(ids) do
		position[id] = i
	end
	table.sort(ids, function(a, b)
		local ra, rb = specs[a].rank, specs[b].rank
		if ra ~= rb then
			return ra > rb
		end
		return position[a] < position[b]
	end)
end

local function isManaged(win)
	local app = win:application()
	if not app or not win:isStandard() or win:isFullScreen() then
		return false
	end
	if floating[win:id()] or config.ignore[app:bundleID() or ""] then
		return false
	end
	local spaces = hs.spaces.windowSpaces(win)
	if not spaces or #spaces ~= 1 then
		return false
	end -- shown on every space
	local ax = hs.axuielement.windowElement(win)
	return ax ~= nil and ax:isAttributeSettable("AXSize") == true
end

-- Some apps refuse the accessibility API (seen: Claude), so hs.window does not list their windows
-- and nothing can move them. The grid leaves their place free instead of covering them.
local function refusesAccess(pid)
	local app = hs.application.applicationForPID(pid)
	if not app or app:kind() ~= 1 or config.ignore[app:bundleID() or ""] then
		return false
	end
	local ax = hs.axuielement.applicationElement(app)
	return ax == nil or ax:attributeValue("AXRole") == nil
end

local function updateArea(screen, space)
	local obstacles, refused, full = {}, {}, screen:frame()
	for _, w in ipairs(hs.window.list(false)) do
		local b, pid = w.kCGWindowBounds, w.kCGWindowOwnerPID
		if w.kCGWindowLayer == 0 and w.kCGWindowAlpha > 0 and b.Width >= 200 and b.Height >= 200 then
			if refused[pid] == nil then
				refused[pid] = refusesAccess(pid)
			end
			if refused[pid] then
				unreachable[w.kCGWindowNumber] = true
				obstacles[#obstacles + 1] = { x = b.X, y = b.Y, w = b.Width, h = b.Height }
			end
		end
	end
	areas[space] = layout.freeArea(full, obstacles, 0.25)
end

local function areaOf(screen, space)
	return areas[space] or screen:frame()
end

local function optionsFor(screen)
	return settings.layoutOptions(config, screen:getUUID())
end

-- Managed windows of the space that `screen` shows: high priority first, then known ones in their
-- order, then new ones. The last ones are the first to leave when there is no room.
local function managedOn(screen, space)
	updateArea(screen, space)
	local here, wins = {}, {}
	for _, win in ipairs(hs.window.visibleWindows()) do
		if win:screen() == screen and isManaged(win) and hs.spaces.windowSpaces(win)[1] == space then
			here[win:id()] = win
		end
	end
	for _, id in ipairs(order[space] or {}) do
		if here[id] then
			wins[#wins + 1] = here[id]
			here[id] = nil
		end
	end
	for _, win in ipairs(hs.window.visibleWindows()) do
		if here[win:id()] then
			wins[#wins + 1] = win
			here[win:id()] = nil
			fresh[win:id()] = order[space] and hs.timer.secondsSinceEpoch() -- the first look at a space is not news
		end
	end
	local ids, byId = {}, {}
	for i, win in ipairs(wins) do
		ids[i], byId[win:id()] = win:id(), win
		specs[ids[i]] = specFor(win:application():bundleID() or "", screen:frame())
	end
	sortByRank(ids)
	order[space] = ids
	return hs.fnutils.imap(ids, function(id)
		return byId[id]
	end)
end

local function specsOf(wins)
	local out = {}
	for i, win in ipairs(wins) do
		out[i] = specs[win:id()]
	end
	return out
end

-- Rectangles for `list`. When minimums do not fit (nowhere to overflow), shrinks them until they do:
-- first a little, to keep the main window and the priority columns, then as much as it takes.
local function rectsFor(screen, space, list)
	local function try(scale, strict)
		local scaled, options = {}, optionsFor(screen)
		options.strict = strict
		for i, s in ipairs(list) do
			scaled[i] = {
				minW = s.minW * scale / 10,
				minH = s.minH * scale / 10,
				idealW = s.idealW,
				idealH = s.idealH,
				weight = s.weight,
				alone = s.alone,
			}
		end
		return layout.arrange(areaOf(screen, space), scaled, config.gap, options)
	end
	for scale = 10, 7, -1 do
		local rects = try(scale, true)
		if rects then
			return rects
		end
	end
	for scale = 10, 0, -1 do
		local rects = try(scale, false)
		if rects then
			return rects
		end
	end
	return {}
end

-- Applies the grid, and lights up the new windows.
local function place(screen, space, wins)
	generation[space] = (generation[space] or 0) + 1
	local current = generation[space]
	local rects = rectsFor(screen, space, specsOf(wins))
	if #rects ~= #wins then
		return
	end
	local function undisturbed()
		return not busy
			and not paused
			and not next(hs.mouse.getButtons())
			and generation[space] == current
			and hs.spaces.activeSpaceOnScreen(screen) == space
	end
	local seconds = animator.run(wins, rects, config.animation)
	mover.after(seconds + 0.05, function()
		if generation[space] == current and not busy then -- if not, the next grid does it
			local seen = undisturbed()
			for i, win in ipairs(wins) do
				local age = hs.timer.secondsSinceEpoch() - (fresh[win:id()] or 0)
				if seen and age < GLOW_LIMIT and config.animation.halo then
					animator.glow(rects[i])
				end
				fresh[win:id()] = nil
			end
		end
	end)
	mover.after(seconds + 0.4, function()
		if not undisturbed() then
			return
		end
		-- twice, so that a slow app is not taken for one that refuses to shrink
		animator.run(wins, rects, { style = "none" })
		mover.after(0.4, function() -- learn the minimum size of apps that did refuse
			if not undisturbed() then
				return
			end
			local grew = false
			for i, win in ipairs(wins) do
				local app, f = win:application(), win:frame()
				if app and win:isVisible() then
					local bundle = app:bundleID() or ""
					local real = learned[bundle] or { w = 0, h = 0 }
					local w = f.w > rects[i].w + 4 and f.w or 0
					local h = f.h > rects[i].h + 4 and f.h or 0
					if w > real.w or h > real.h then
						learned[bundle] = { w = math.max(w, real.w), h = math.max(h, real.h) }
						grew = true
					end
				end
			end
			if grew then
				placed[space] = nil
				lastRaw = nil
			end
		end)
	end)
end

local function isIn(id, space)
	return hs.fnutils.contains(hs.spaces.windowSpaces(id) or {}, space)
end

local function isEmpty(space)
	local own = hs.fnutils.filter(hs.spaces.windowsForSpace(space) or {}, function(id)
		return #(hs.spaces.windowSpaces(id) or {}) == 1
	end)
	return #own <= EMPTY_SPACE_WINDOWS
end

-- First other space of the screen with room for the window `new`: one already seen, or an empty one.
local function spaceWithRoom(screen, current, new)
	for _, space in ipairs(hs.spaces.spacesForScreen(screen) or {}) do
		if space ~= current and hs.spaces.spaceType(space) == "user" then
			if order[space] then
				local ids = hs.fnutils.ifilter(order[space], function(id)
					return specs[id] ~= nil and isIn(id, space)
				end)
				ids[#ids + 1] = new
				sortByRank(ids) -- the order that the grid will have there
				local list = hs.fnutils.imap(ids, function(id)
					return specs[id]
				end)
				local _, over =
					layout.fit(areaOf(screen, space), list, config.gap, config.maxWindows, optionsFor(screen))
				if #over == 0 then
					return space
				end
			elseif isEmpty(space) then
				return space
			end
		end
	end
end

local function finish()
	busy, lastRaw = false, nil
end
mover.onError = finish

-- Moves one window out. Stays with it if the user was using it; otherwise comes back.
local function overflow(screen, space, win)
	busy, busySince = true, hs.timer.secondsSinceEpoch()
	local focused, front = hs.window.focusedWindow(), hs.application.frontmostApplication()
	local id, spec = win:id(), specs[win:id()]
	local side -- edge of the screen through which the window left
	placed[space] = nil
	local function fail(why, count)
		fails[id] = (fails[id] or 0) + (count or 1)
		print("overflow failed for window " .. id .. ": " .. why)
	end
	local function back()
		if focused and focused ~= win and focused:application() then
			focused:focus()
		elseif not focused and front then
			front:activate() -- its window is out of reach, see refusesAccess
		end
		if side and config.animation.halo and hs.spaces.activeSpaceOnScreen(screen) == space then
			animator.edgeGlow(screen:frame(), side, hs.image.imageFromAppBundle(spec.bundle))
		end
		finish()
	end
	local function go(target)
		mover.carry(win, target, config.idleSeconds, function(result)
			if result == "user" then
				return back() -- the next grid tries again
			elseif result == "moved" then
				order[space] = hs.fnutils.filter(order[space] or {}, function(other)
					return other ~= id
				end)
				order[target] = order[target] or {}
				table.insert(order[target], id)
				specs[id], placed[target], fails[id], fresh[id] = spec, nil, nil, nil
				if focused == win then
					return finish()
				end
				local spaces = hs.spaces.spacesForScreen(screen) or {}
				local from, to = hs.fnutils.indexOf(spaces, space), hs.fnutils.indexOf(spaces, target)
				side = from and to and (to > from and "right" or "left")
			else
				fail("could not be carried to space " .. target)
			end
			if hs.spaces.activeSpaceOnScreen(screen) == space then
				return back()
			end
			mover.show(screen, space, back)
		end)
	end
	local target = spaceWithRoom(screen, space, id)
	if target then
		return go(target)
	end
	if #(hs.spaces.spacesForScreen(screen) or {}) >= config.maxSpaces then
		fail("the screen already has " .. config.maxSpaces .. " spaces", MAX_FAILS)
		return finish()
	end
	mover.add(screen, function(new)
		if new then
			order[new] = {}
			return go(new)
		end
		fail("the new space was not created")
		finish()
	end)
end

local function firstOverflow(screen, space, wins)
	if not config.overflow then
		return nil
	end
	local area, options = areaOf(screen, space), optionsFor(screen)
	local _, over = layout.fit(area, specsOf(wins), config.gap, config.maxWindows, options)
	for _, i in ipairs(over) do
		if (fails[wins[i]:id()] or 0) < MAX_FAILS then
			return wins[i]
		end
	end
end

-- With the settings open no window leaves: the user is trying things.
local function userIsIdle()
	return not panel.isOpen() and hs.host.idleTime() >= config.idleSeconds and not next(hs.mouse.getButtons())
end

local function tile(screen, force)
	local space = hs.spaces.activeSpaceOnScreen(screen)
	if not space or hs.spaces.spaceType(space) ~= "user" then
		return
	end
	local wins = managedOn(screen, space)
	local area = areaOf(screen, space)
	local parts = { area.x, area.y, area.w, area.h }
	for _, win in ipairs(wins) do
		parts[#parts + 1] = win:id()
	end
	local signature = table.concat(parts, ",")
	local due = waiting[space] and not paused and userIsIdle()
	if not force and not due and placed[space] == signature then
		return
	end
	waiting[space] = nil
	local extra = firstOverflow(screen, space, wins)
	if extra and not paused and userIsIdle() then
		return overflow(screen, space, extra)
	end
	placed[space] = signature
	if extra then
		-- Everything is visible meanwhile, only smaller. The window moves when the user is idle.
		waiting[space] = true
	end
	if #wins > 0 then
		place(screen, space, wins)
	end
end

local function tileAll(force)
	for _, screen in ipairs(hs.screen.allScreens()) do
		if busy then
			return
		end
		tile(screen, force)
	end
end

-- Forgets closed windows.
local function prune()
	for _, map in ipairs({ specs, floating, fails, unreachable, fresh }) do
		for id in pairs(map) do
			if #(hs.spaces.windowSpaces(id) or {}) == 0 then
				map[id] = nil
			end
		end
	end
end

-- Cheap check of what is on screen: ids and the screen of each window, not sizes, so that
-- a window resized by hand keeps its size until a window opens, closes or changes place.
local function rawSignature()
	local parts = {}
	for _, w in ipairs(hs.window.list(false)) do
		if w.kCGWindowLayer == 0 then
			local b = w.kCGWindowBounds
			local s = hs.screen.find({ x = b.X + b.Width / 2, y = b.Y + b.Height / 2 })
			local place = w.kCGWindowNumber .. "@" .. (s and s:id() or 0)
			if unreachable[w.kCGWindowNumber] then -- the grid goes around it, so its size matters
				place = place .. ":" .. table.concat({ b.X, b.Y, b.Width, b.Height }, ",")
			end
			parts[#parts + 1] = place
		end
	end
	table.sort(parts)
	for _, screen in ipairs(hs.screen.allScreens()) do
		parts[#parts + 1] = tostring(screen:frame()) .. tostring(hs.spaces.activeSpaceOnScreen(screen))
	end
	return table.concat(parts, " ")
end

-- What the panel draws for each screen: the grid that its visible space gets.
local function previews()
	local out = {}
	for _, screen in ipairs(hs.screen.allScreens()) do
		local space, frame = hs.spaces.activeSpaceOnScreen(screen), screen:frame()
		local list, rects = {}, {}
		for _, id in ipairs(order[space] or {}) do
			if specs[id] and not config.ignore[specs[id].bundle] then
				list[#list + 1] = specs[id]
			end
		end
		for i, r in ipairs(rectsFor(screen, space, list)) do
			rects[i] = { x = r.x - frame.x, y = r.y - frame.y, w = r.w, h = r.h, app = list[i].bundle }
		end
		out[#out + 1] = {
			id = screen:getUUID(),
			name = screen:name(),
			w = frame.w,
			h = frame.h,
			layout = optionsFor(screen).mode,
			rects = rects,
		}
	end
	return out
end

local function refreshPanel()
	if panel.isOpen() then
		panel.refresh(previews())
	end
end

local host = {
	state = function()
		local known, now = {}, {}
		for _, map in ipairs({ config.apps, config.ignore, config.priority }) do
			for bundle in pairs(map) do
				known[bundle] = true
			end
		end
		for _, key in ipairs(settings.PLAIN) do
			now[key] = config[key]
		end
		now.animation, now.ignore = config.animation, config.ignore
		local access = hs.screen.accessibilitySettings()
		now.reduceMotion, now.reduceTransparency = access.ReduceMotion, access.ReduceTransparency
		return {
			saved = settings.sanitize(hs.settings.get(SAVED), base),
			now = now,
			known = known,
			previews = previews(),
		}
	end,
	-- raw: everything that the panel changed, or nil to go back to config.lua.
	change = function(raw)
		if raw then
			hs.settings.set(SAVED, settings.sanitize(raw, base))
		else
			hs.settings.clear(SAVED)
		end
		config = settings.resolve(base, raw)
		placed, fails, waiting, lastRaw = {}, {}, {}, nil -- the next tick makes the grids again
		for id, spec in pairs(specs) do
			specs[id] = specFor(spec.bundle, spec.frame)
		end
		for space, ids in pairs(order) do
			order[space] = hs.fnutils.ifilter(ids, function(id)
				return specs[id] ~= nil
			end)
			sortByRank(order[space])
		end
		refreshPanel()
	end,
}

local function openPanel()
	panel.open(host)
end

local candidate
local function tick()
	if busy and hs.timer.secondsSinceEpoch() - busySince > BUSY_LIMIT then
		print("panestro: a move did not finish, starting again")
		mover.cancel()
		finish()
	end
	if paused or busy or animator.active() or next(hs.mouse.getButtons()) then
		return
	end
	for _, screen in ipairs(hs.screen.allScreens()) do
		if waiting[hs.spaces.activeSpaceOnScreen(screen)] and userIsIdle() then
			return tileAll(false)
		end
	end
	local raw = rawSignature()
	if raw == lastRaw then
		return
	end
	if raw ~= candidate then
		candidate = raw
		return
	end -- wait until it is stable
	lastRaw = raw
	prune()
	tileAll(false)
	refreshPanel()
end

local menu = hs.menubar.new()
local function stateName()
	return paused and "Paused" or "Automatic"
end

local function loadIcon(name)
	return hs.image.imageFromPath(hs.configdir .. "/icons/" .. name .. ".tiff")
end
local icons = { auto = loadIcon("auto"), paused = loadIcon("paused") } -- sources: the .svg files

local function refreshMenu()
	local icon = paused and icons.paused or icons.auto
	if icon then
		menu:setIcon(icon, true) -- template: macOS colors it for the light or dark bar
	else
		menu:setTitle(paused and "▦ ⏸" or "▦")
	end
	menu:setTooltip("Panestro: " .. stateName())
end

local function setPaused(value)
	paused = value
	mover.cancel()
	animator.finish()
	finish()
	refreshMenu()
	hs.alert.show(paused and "Panestro: paused" or "Panestro: automatic")
end

local function tileNow()
	if busy then
		return
	end
	fails = {}
	tileAll(true)
end

local function toggleFloat()
	local win = hs.window.focusedWindow()
	if not win then
		return
	end
	floating[win:id()] = not floating[win:id()] or nil
	hs.alert.show(floating[win:id()] and "Window floats" or "Window in the grid")
	lastRaw = nil
end

menu:setMenu(function()
	return {
		{ title = "Panestro: Window Organizer", disabled = true },
		{ title = stateName(), disabled = true },
		{ title = "-" },
		{
			title = paused and "Resume" or "Pause",
			fn = function()
				setPaused(not paused)
			end,
		},
		{ title = "Arrange now", fn = tileNow },
		{ title = "Float or tile this window", fn = toggleFloat },
		{ title = "-" },
		{ title = "Settings…", fn = openPanel },
		{ title = "Reload configuration", fn = hs.reload },
	}
end)
refreshMenu()

local mods = { "ctrl", "alt", "cmd" }
hs.hotkey.bind(mods, "P", function()
	setPaused(not paused)
end)
hs.hotkey.bind(mods, "G", tileNow)
hs.hotkey.bind(mods, "F", toggleFloat)
hs.hotkey.bind(mods, "S", openPanel)

-- Global on purpose: a local timer would be collected and stop.
WindowGrid = {
	timer = hs.timer.doEvery(0.4, function()
		local ok, err = xpcall(tick, debug.traceback)
		if not ok then
			print("panestro: " .. err)
			if busy then
				mover.cancel()
				finish()
			end
		end
	end),
	state = function()
		return { paused = paused, busy = busy, order = order, learned = learned, fails = fails, waiting = waiting }
	end,
	setPaused = setPaused,
	openPanel = openPanel,
	change = host.change,
	menu = menu,
}

-- Also runs before a reload: never leave the mouse pressed or a window in the middle of its way.
hs.shutdownCallback = function()
	mover.cancel()
	animator.finish()
end
