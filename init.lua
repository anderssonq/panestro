-- Automatic window grid. Settings: config.lua. Layout math: layout.lua. Spaces: spacemover.lua.
require("hs.ipc")
local config = require("config")
local layout = require("layout")
local mover = require("spacemover")

local BUSY_LIMIT = 40 -- seconds; longer than the longest move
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
local lastRaw

local function specFor(win, frame)
	local bundle = win:application():bundleID() or ""
	local base, real = config.apps[bundle] or config.default, learned[bundle] or { w = 0, h = 0 }
	return {
		minW = math.min(math.max(base.minW, real.w), frame.w - 2 * config.gap),
		minH = math.min(math.max(base.minH, real.h), frame.h - 2 * config.gap),
		idealW = base.idealW,
		idealH = base.idealH,
		weight = base.weight,
	}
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

-- Managed windows of the space that `screen` shows: known ones in their order, then new ones.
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
		end
	end
	local ids = {}
	for i, win in ipairs(wins) do
		ids[i] = win:id()
		specs[ids[i]] = specFor(win, screen:frame())
	end
	order[space] = ids
	return wins
end

local function specsOf(wins)
	local out = {}
	for i, win in ipairs(wins) do
		out[i] = specs[win:id()]
	end
	return out
end

-- Applies the grid. When minimums do not fit (nowhere to overflow), shrinks them until they do.
local function place(screen, space, wins)
	generation[space] = (generation[space] or 0) + 1
	local current = generation[space]
	local list, rects = specsOf(wins), nil
	for scale = 10, 0, -1 do
		local scaled = {}
		for i, s in ipairs(list) do
			scaled[i] = {
				minW = s.minW * scale / 10,
				minH = s.minH * scale / 10,
				idealW = s.idealW,
				idealH = s.idealH,
				weight = s.weight,
			}
		end
		rects = layout.arrange(areaOf(screen, space), scaled, config.gap)
		if rects then
			break
		end
	end
	local function apply()
		for i, win in ipairs(wins) do
			win:setFrame(rects[i], 0)
		end
	end
	local function undisturbed()
		return not busy
			and not paused
			and not next(hs.mouse.getButtons())
			and generation[space] == current
			and hs.spaces.activeSpaceOnScreen(screen) == space
	end
	apply()
	mover.after(0.4, function()
		if not undisturbed() then
			return
		end
		apply() -- twice, so that a slow app is not taken for one that refuses to shrink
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

-- First other space of the screen with room for `spec`: one already seen, or an empty one.
local function spaceWithRoom(screen, current, spec)
	for _, space in ipairs(hs.spaces.spacesForScreen(screen) or {}) do
		if space ~= current and hs.spaces.spaceType(space) == "user" then
			if order[space] then
				local list = {}
				for _, id in ipairs(order[space]) do
					if specs[id] and isIn(id, space) then
						list[#list + 1] = specs[id]
					end
				end
				list[#list + 1] = spec
				if #list <= config.maxWindows and layout.arrange(areaOf(screen, space), list, config.gap) then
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
				specs[id], placed[target], fails[id] = spec, nil, nil
				if focused == win then
					return finish()
				end
			else
				fail("could not be carried to space " .. target)
			end
			if hs.spaces.activeSpaceOnScreen(screen) == space then
				return back()
			end
			mover.show(screen, space, back)
		end)
	end
	local target = spaceWithRoom(screen, space, spec)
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
	local _, over = layout.fit(areaOf(screen, space), specsOf(wins), config.gap, config.maxWindows)
	for _, i in ipairs(over) do
		if (fails[wins[i]:id()] or 0) < MAX_FAILS then
			return wins[i]
		end
	end
end

local function userIsIdle()
	return hs.host.idleTime() >= config.idleSeconds and not next(hs.mouse.getButtons())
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
	for _, map in ipairs({ specs, floating, fails, unreachable }) do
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

local candidate
local function tick()
	if busy and hs.timer.secondsSinceEpoch() - busySince > BUSY_LIMIT then
		print("window grid: a move did not finish, starting again")
		mover.cancel()
		finish()
	end
	if paused or busy or next(hs.mouse.getButtons()) then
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
end

local menu = hs.menubar.new()
local function stateName()
	return paused and "En pausa" or "Automático"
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
	menu:setTooltip("Organizador de ventanas: " .. stateName())
end

local function setPaused(value)
	paused = value
	mover.cancel()
	finish()
	refreshMenu()
	hs.alert.show(paused and "Ventanas: en pausa" or "Ventanas: automático")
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
	hs.alert.show(floating[win:id()] and "Ventana libre" or "Ventana en la cuadrícula")
	lastRaw = nil
end

menu:setMenu(function()
	return {
		{ title = "Organizador de ventanas", disabled = true },
		{ title = stateName(), disabled = true },
		{ title = "-" },
		{
			title = paused and "Reanudar" or "Pausar",
			fn = function()
				setPaused(not paused)
			end,
		},
		{ title = "Organizar ahora", fn = tileNow },
		{ title = "Soltar o fijar esta ventana", fn = toggleFloat },
		{ title = "-" },
		{ title = "Recargar configuración", fn = hs.reload },
	}
end)
refreshMenu()

local mods = { "ctrl", "alt", "cmd" }
hs.hotkey.bind(mods, "P", function()
	setPaused(not paused)
end)
hs.hotkey.bind(mods, "G", tileNow)
hs.hotkey.bind(mods, "F", toggleFloat)

-- Global on purpose: a local timer would be collected and stop.
WindowGrid = {
	timer = hs.timer.doEvery(0.4, function()
		local ok, err = xpcall(tick, debug.traceback)
		if not ok then
			print("window grid: " .. err)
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
	menu = menu,
}

hs.shutdownCallback = mover.cancel -- also runs before a reload: never leave the mouse pressed
