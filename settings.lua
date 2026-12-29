-- Owns: joining config.lua with what the panel saved. No Hammerspoon calls, so it runs in any Lua.
local M = {}

local LAYOUTS = { auto = true, columns = true, main = true }
local STYLES = { none = true, smooth = true, spring = true, wave = true }
local PRIORITIES = { high = 3, normal = 2, low = 1 }
M.PLAIN = { "gap", "maxWindows", "maxColumns", "mainRatio", "overflow" } -- fields with one value
M.HIGH = PRIORITIES.high
M.LOCKED = "org.hammerspoon.Hammerspoon" -- the panel itself must never enter the grid

local function number(value, min, max, whole)
	if type(value) ~= "number" or value ~= value then
		return nil
	end
	value = math.max(min, math.min(max, value))
	return whole and math.floor(value + 0.5) or value
end

local function boolean(value)
	if type(value) == "boolean" then
		return value
	end
end

local function tableOf(value)
	return type(value) == "table" and value or {}
end

-- Keeps only known fields with valid values: the input comes from the panel or from disk.
function M.sanitize(raw, base)
	raw = tableOf(raw)
	local animation = tableOf(raw.animation)
	local out = {
		gap = number(raw.gap, 0, 40, true),
		maxWindows = number(raw.maxWindows, 1, 12, true),
		maxColumns = number(raw.maxColumns, 1, 6, true),
		mainRatio = number(raw.mainRatio, 0.3, 0.8),
		overflow = boolean(raw.overflow),
		animation = {
			style = STYLES[animation.style] and animation.style or nil,
			duration = number(animation.duration, 0.1, 1),
			halo = boolean(animation.halo),
		},
		screens = {},
		apps = {},
	}
	for uuid, layout in pairs(tableOf(raw.screens)) do
		if type(uuid) == "string" and LAYOUTS[layout] then
			out.screens[uuid] = layout
		end
	end
	for bundle, app in pairs(tableOf(raw.apps)) do
		if type(bundle) == "string" and bundle ~= M.LOCKED and type(app) == "table" then
			local clean = {
				priority = PRIORITIES[app.priority] and app.priority or nil,
				size = base.sizes[app.size] and app.size or nil,
				ignore = boolean(app.ignore),
			}
			if next(clean) then
				out.apps[bundle] = clean
			end
		end
	end
	return out
end

-- config.lua with the saved changes on top. Never changes `base`.
function M.resolve(base, raw)
	local saved, out = M.sanitize(raw, base), {}
	for key, value in pairs(base) do
		out[key] = value
	end
	for _, key in ipairs(M.PLAIN) do
		if saved[key] ~= nil then
			out[key] = saved[key]
		end
	end
	out.animation, out.apps, out.ignore = {}, {}, {}
	for key, value in pairs(base.animation) do
		out.animation[key] = value
	end
	for key, value in pairs(saved.animation) do
		out.animation[key] = value
	end
	for bundle, spec in pairs(base.apps) do
		out.apps[bundle] = spec
	end
	for bundle, value in pairs(base.ignore) do
		out.ignore[bundle] = value
	end
	out.screens, out.priority = saved.screens, {}
	for bundle, app in pairs(saved.apps) do
		out.priority[bundle] = app.priority
		out.apps[bundle] = app.size and base.sizes[app.size] or out.apps[bundle]
		if app.ignore ~= nil then
			out.ignore[bundle] = app.ignore
		end
	end
	return out
end

function M.rank(config, bundle)
	return PRIORITIES[config.priority[bundle]] or PRIORITIES.normal
end

function M.layoutOptions(config, uuid)
	return {
		mode = config.screens[uuid] or config.layout,
		maxColumns = config.maxColumns,
		mainRatio = config.mainRatio,
	}
end

return M
