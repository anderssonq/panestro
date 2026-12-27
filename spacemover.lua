-- Moves windows between spaces and creates spaces on macOS 27.
-- hs.spaces.moveWindowToSpace has no effect there, so a window is carried by its title bar while the
-- space changes with ctrl+arrow. hs.spaces.addSpaceToScreen looks for Mission Control in the Dock,
-- but its controls are now in WindowManager.
local M = {}
local event, types = hs.eventtap.event, hs.eventtap.event.types
local STEP = 0.9 -- seconds for the space animation

-- Timers must stay referenced or Lua collects them before they fire.
local pending = {}
local holding = false -- the left button is down because of a carry
local openedMissionControl = false

-- Called after an error inside a move, once everything is cancelled.
M.onError = function() end

local function after(seconds, fn)
	local t
	t = hs.timer.doAfter(seconds, function()
		pending[t] = nil
		local ok, err = xpcall(fn, debug.traceback)
		if not ok then
			print("window grid: " .. err)
			M.cancel()
			M.onError()
		end
	end)
	pending[t] = true
end
M.after = after

local function indexOf(list, value)
	for i, v in ipairs(list or {}) do
		if v == value then
			return i
		end
	end
end

local function pressArrow(dir)
	for _, down in ipairs({ true, false }) do
		event.newKeyEvent({ "ctrl" }, dir, down):setFlags({ ctrl = true, fn = true }):post()
	end
end

-- Presses ctrl+arrow until `screen` shows `target`. The pointer must be on that screen.
local function walk(screen, target, done)
	local spaces = hs.spaces.spacesForScreen(screen)
	local from, to = indexOf(spaces, hs.spaces.activeSpaceOnScreen(screen)), indexOf(spaces, target)
	if not from or not to then
		return done(false)
	end
	local left, dir = math.abs(to - from), to > from and "right" or "left"
	local function step()
		if left == 0 then
			return done(hs.spaces.activeSpaceOnScreen(screen) == target)
		end
		left = left - 1
		pressArrow(dir)
		after(STEP, step)
	end
	step()
end

-- Shows `target` on `screen`, then puts the pointer back.
function M.show(screen, target, done)
	local pointer = hs.mouse.absolutePosition()
	hs.mouse.absolutePosition(hs.geometry.rect(screen:fullFrame()).center)
	walk(screen, target, function(ok)
		hs.mouse.absolutePosition(pointer)
		done(ok)
	end)
end

local function release(point)
	if holding then
		holding = false
		event.newMouseEvent(types.leftMouseUp, point or hs.mouse.absolutePosition()):post()
	end
end

local function handsOff(seconds)
	return hs.host.idleTime() >= seconds and not next(hs.mouse.getButtons())
end

-- Carries `win` to `target` and stays there. done("moved"), done("failed"), or done("user") when
-- the user touched the keyboard or mouse before it started.
function M.carry(win, target, idleSeconds, done)
	if not handsOff(idleSeconds) then
		return done("user")
	end
	local screen, pointer = win:screen(), hs.mouse.absolutePosition()
	win:focus()
	after(0.3, function()
		if not handsOff(0.3) then
			return done("user")
		end
		local zoom = win:zoomButtonRect()
		if not zoom or zoom.w == 0 or hs.window.focusedWindow() ~= win then
			return done("failed")
		end
		-- Just right of the green button: draggable in every app, and never a browser tab.
		local p = { x = zoom.x + zoom.w + 4, y = zoom.y + zoom.h / 2 }
		local q = { x = p.x + 4, y = p.y + 2 }
		hs.mouse.absolutePosition(p)
		holding = true
		event.newMouseEvent(types.leftMouseDown, p):post()
		after(0.15, function()
			event.newMouseEvent(types.leftMouseDragged, q):post()
			after(0.15, function()
				walk(screen, target, function()
					release(q)
					after(0.3, function()
						hs.mouse.absolutePosition(pointer)
						done(indexOf(hs.spaces.windowSpaces(win), target) and "moved" or "failed")
					end)
				end)
			end)
		end)
	end)
end

local function missionControlDisplay(screenID)
	local app = hs.application.applicationsForBundleID("com.apple.WindowManager")[1]
	local root = app and hs.axuielement.applicationElement(app)
	local any
	for _, el in ipairs(root and root:attributeValue("AXChildren") or {}) do
		if el.AXIdentifier == "mc.display" then
			any = true
			if el.AXDisplayID == screenID then
				return el, true
			end
		end
	end
	return nil, any
end

local function find(el, id, depth)
	if el.AXIdentifier == id then
		return el
	end
	if depth == 0 then
		return nil
	end
	for _, child in ipairs(el:attributeValue("AXChildren") or {}) do
		local hit = find(child, id, depth - 1)
		if hit then
			return hit
		end
	end
end

local function closeMissionControl()
	openedMissionControl = false
	local _, open = missionControlDisplay()
	if open then
		hs.spaces.toggleMissionControl()
	end
end

-- Stops everything in progress and leaves the mouse and Mission Control as the user expects.
function M.cancel()
	for t in pairs(pending) do
		t:stop()
	end
	pending = {}
	release()
	if openedMissionControl then
		closeMissionControl()
		after(1, closeMissionControl) -- it may still have been opening
	end
end

-- Adds a space at the end of `screen`. done(id), or done(nil) when it was not created.
function M.add(screen, done)
	local before, id = hs.spaces.spacesForScreen(screen) or {}, screen:id()
	local _, open = missionControlDisplay(id)
	if not open then
		hs.spaces.toggleMissionControl()
	end
	openedMissionControl = true
	local tries, pressed = 0, false
	local function finish(space)
		closeMissionControl()
		after(0.9, function()
			done(space)
		end)
	end
	local function poll()
		tries = tries + 1
		if not pressed then
			local display = missionControlDisplay(id)
			local button = display and find(display, "mc.spaces.add", 4)
			if button then
				button:doAXPress()
				pressed = true
			end
		else
			for _, space in ipairs(hs.spaces.spacesForScreen(screen) or {}) do
				if not indexOf(before, space) then
					return finish(space)
				end
			end
		end
		if tries >= 20 then
			return finish(nil)
		end
		after(0.15, poll)
	end
	after(0.5, poll)
end

return M
