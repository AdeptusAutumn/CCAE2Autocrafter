--[[
    AE2 Auto Stock Crafter v3
    Module: autocrafter.config

    Constants, in-memory configuration defaults, and config persistence.
    Owns the single shared `config` table that every other module reads.

    Target: Lua 5.1 (CC:Tweaked 1.20.1)
]]

local CONFIG_FILE = "autocrafter.cfg"
local STARTUP_FILE = "startup.lua"

-- Seconds between full AE2 status polls in the live monitor.
local CHECK_INTERVAL = 5

-- Advanced Peripherals 0.7 submits a craft job asynchronously; how long to wait
-- before verifying that the job actually started.
local CRAFT_VERIFY_DELAY = 0.6

-- Legal values for Monitor.setTextScale() in CC:Tweaked: multiples of 0.5
-- between 0.5 and 5 inclusive. Any other value throws. Never pass anything
-- outside this list.
local MONITOR_SCALES = { 0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 3.5, 4.0, 4.5, 5.0 }
local DEFAULT_MONITOR_SCALE = 0.5

local VERSION = "3"

local config = {
    items = {},
    useMonitor = false,
    monitorName = nil,
    monitorScale = DEFAULT_MONITOR_SCALE,
    startupEnabled = false,
    -- Whether the external monitor auto-rotates pages on each refresh.
    -- Defaults to true so a v2 config upgraded in place behaves like v2.
    slideshowEnabled = true
}

local function saveConfig()
    local file = fs.open(CONFIG_FILE, "w")

    if not file then
        return false, "Could not open config file."
    end

    file.write(textutils.serialize(config))
    file.close()

    return true
end

local function loadConfig()
    if not fs.exists(CONFIG_FILE) then
        return
    end

    local file = fs.open(CONFIG_FILE, "r")

    if not file then
        return
    end

    local contents = file.readAll()
    file.close()

    local ok, data = pcall(textutils.unserialize, contents)

    if ok and type(data) == "table" then
        config = data
    end

    if type(config.items) ~= "table" then
        config.items = {}
    end

    -- Migrate legacy v1 items that only had `threshold`
    for _, item in ipairs(config.items) do
        if item.minThreshold == nil then
            item.minThreshold = tonumber(item.threshold) or 0
        end
        if item.maxThreshold == nil then
            item.maxThreshold = tonumber(item.threshold) or item.minThreshold
        end
        if item.maxThreshold < item.minThreshold then
            item.maxThreshold = item.minThreshold
        end
    end

    if config.useMonitor == nil then
        config.useMonitor = false
    end

    if config.monitorScale == nil then
        config.monitorScale = DEFAULT_MONITOR_SCALE
    end

    if config.startupEnabled == nil then
        config.startupEnabled = false
    end

    if config.slideshowEnabled == nil then
        config.slideshowEnabled = true
    end
end

-- Small helpers for the monitor-scale setting so the legal-value list lives in
-- exactly one place.
local function normalizeMonitorScale(scale)
    scale = tonumber(scale)

    if scale == nil then
        return DEFAULT_MONITOR_SCALE
    end

    -- Snap to the closest legal value rather than risking a throw on render.
    local best = MONITOR_SCALES[1]
    local bestDelta = math.abs(scale - best)

    for _, candidate in ipairs(MONITOR_SCALES) do
        local delta = math.abs(scale - candidate)
        if delta < bestDelta then
            best = candidate
            bestDelta = delta
        end
    end

    return best
end

-- Returns the next/previous legal scale, wrapping around.
local function cycleMonitorScale(scale, direction)
    scale = normalizeMonitorScale(scale)
    direction = (tonumber(direction) or 1) < 0 and -1 or 1

    local index = 1

    for i, candidate in ipairs(MONITOR_SCALES) do
        if candidate == scale then
            index = i
            break
        end
    end

    index = index + direction

    if index < 1 then
        index = #MONITOR_SCALES
    elseif index > #MONITOR_SCALES then
        index = 1
    end

    return MONITOR_SCALES[index]
end

loadConfig()

return {
    CONFIG_FILE = CONFIG_FILE,
    STARTUP_FILE = STARTUP_FILE,
    CHECK_INTERVAL = CHECK_INTERVAL,
    CRAFT_VERIFY_DELAY = CRAFT_VERIFY_DELAY,
    VERSION = VERSION,
    MONITOR_SCALES = MONITOR_SCALES,
    DEFAULT_MONITOR_SCALE = DEFAULT_MONITOR_SCALE,
    config = config,
    saveConfig = saveConfig,
    loadConfig = loadConfig,
    normalizeMonitorScale = normalizeMonitorScale,
    cycleMonitorScale = cycleMonitorScale
}
