-- Owns: the settings window (panel.html) and the messages with it. Does not: decide the grid or save.
local motion = require("motion")
local settings = require("settings")
local M = {}

local view, controller
local picker -- timer, referenced so that Lua does not collect it
local unzoomed -- frame before the zoom, to go back to it
local icons = {} -- bundle id -> data URL, or false when the app has no icon
local picked = {} -- bundle id -> true: added by hand with "Choose another app"

local function iconFor(bundle)
	if icons[bundle] == nil then
		local image = hs.image.imageFromAppBundle(bundle)
		icons[bundle] = image and image:setSize({ w = 40, h = 40 }):encodeAsURLString() or false
	end
	return icons[bundle] or nil
end

-- Open apps, apps with settings and apps picked by hand; only the installed ones.
local function listApps(known)
	local running, seen, out = {}, {}, {}
	for _, app in ipairs(hs.application.runningApplications()) do
		if app:kind() == 1 and app:bundleID() then
			running[app:bundleID()] = true
		end
	end
	for _, set in ipairs({ running, known, picked }) do
		for bundle in pairs(set) do
			local name = not seen[bundle] and hs.application.nameForBundleID(bundle)
			seen[bundle] = true
			if name and bundle ~= settings.LOCKED then
				out[#out + 1] = { id = bundle, name = name, open = running[bundle] or false, icon = iconFor(bundle) }
			end
		end
	end
	table.sort(out, function(a, b)
		return a.name:lower() < b.name:lower()
	end)
	return out
end

local function send(name, data)
	if view then
		view:evaluateJavaScript(name .. "(" .. hs.json.encode(data) .. ")")
	end
end

local function sendAll(host)
	local state = host.state()
	state.apps = listApps(state.known)
	state.known = nil
	send("load", state)
end

local function pickApp(host)
	local chosen = hs.dialog.chooseFileOrFolder("Choose an app", "/Applications", true, false, false, { "app" })
	local info = chosen and chosen["1"] and hs.application.infoForBundlePath(chosen["1"])
	if info and info.CFBundleIdentifier then
		picked[info.CFBundleIdentifier] = true
		sendAll(host)
	end
end

local function minimized()
	local win = view:hswindow()
	return win ~= nil and win:isMinimized()
end

-- In use: open and not in the Dock.
function M.isOpen()
	return view ~= nil and not minimized()
end

function M.close()
	if view then
		view:delete()
		view = nil
	end
end

-- Fills the screen, or goes back to the size it had. After a move or a resize by hand it fills again.
local function zoom()
	local win = view:hswindow()
	if not win then
		return
	end
	local now, full = hs.geometry.rect(view:frame()), win:screen():frame()
	if unzoomed and motion.near(now, full, 2) then
		view:frame(unzoomed)
		unzoomed = nil
	else
		unzoomed = now
		view:frame(full)
	end
end

function M.refresh(previews)
	send("preview", previews)
end

-- host.state() gives what the panel shows; host.change(raw) gets the settings after each change.
function M.open(host)
	if view then
		if minimized() then
			view:hswindow():unminimize()
		end
		view:show():bringToFront()
		return hs.focus()
	end
	local file = io.open(hs.configdir .. "/panel.html", "r")
	if not file then
		return hs.alert.show("panel.html is missing")
	end
	local html = file:read("a")
	file:close()

	controller = hs.webview.usercontent.new("grid"):setCallback(function(message)
		local body = message.body
		if type(body) ~= "table" or not view then
			return
		elseif body.action == "ready" then
			sendAll(host)
		elseif body.action == "change" then
			host.change(body.settings)
		elseif body.action == "reset" then
			host.change(nil)
			sendAll(host)
		elseif body.action == "pick" then
			picker = hs.timer.doAfter(0, function()
				pickApp(host)
			end)
		elseif body.action == "close" then
			M.close()
		elseif body.action == "minimize" and view:hswindow() then
			view:hswindow():minimize()
		elseif body.action == "zoom" then
			zoom()
		end
	end)

	local screen = hs.screen.mainScreen():frame()
	local w, h = math.min(860, screen.w - 40), math.min(760, screen.h - 40)
	local rect = { x = screen.x + (screen.w - w) / 2, y = screen.y + (screen.h - h) / 2, w = w, h = h }
	view = hs.webview.new(rect, { developerExtrasEnabled = false }, controller)
	view:windowTitle("")
	-- HUD is the only style of Hammerspoon with glass behind the page. macOS draws no buttons in it
	-- except a small close one, so the page has its own. The empty title bar is there to drag.
	view:windowStyle({ "titled", "miniaturizable", "resizable", "utility", "HUD" })
	view:transparent(true)
	view:allowTextEntry(true)
	view:darkMode(true) -- dark glass, also when macOS is in light mode
	view:deleteOnClose(true)
	local this = view
	unzoomed = nil
	view:windowCallback(function(action)
		if action == "closing" and view == this then
			view = nil
		end
	end)
	view:html(html)
	view:show():bringToFront()
	hs.focus()
end

return M
