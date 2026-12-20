--[[
    AE2 Auto Stock Crafter v3.4
    Module: autocrafter.config

    Constants, in-memory configuration defaults, and config persistence.
    Owns the single shared `config` table that every other module reads.

    Target: Lua 5.1 (CC:Tweaked 1.20.1)
]]

local CONFIG_FILE = "autocrafter.cfg"
local STARTUP_FILE = "startup.lua"

-- Seconds between full AE2 status polls in the live monitor.
local CHECK_INTERVAL = 5

-- Seconds to wait before verifying that a craft job actually started. Both
-- Advanced Peripherals 0.7 and 0.8 calculate the recipe asynchronously.
local CRAFT_VERIFY_DELAY = 0.6

-- Advanced Peripherals 0.8 hands back a job object and keeps calculating in the
-- background. How long to watch that object for a definite started/failed
-- state, and how often to look.
local CRAFT_JOB_TIMEOUT = 3
local CRAFT_JOB_POLL_INTERVAL = 0.1

-- How long a requested craft is assumed to still be running when nothing else
-- can confirm it (no usable job object, and isCrafting() says false or cannot
-- be asked). Deliberately generous: a duplicate job costs a whole CPU, while
-- waiting a little longer costs nothing but time.
local CRAFT_INFLIGHT_TIMEOUT = 300

-- Backoff before re-requesting an item whose craft finished without bringing
-- stock up. Doubles per attempt, capped.
local CRAFT_RETRY_BASE = 30
local CRAFT_RETRY_CAP = 600

-- Legal values for Monitor.setTextScale() in CC:Tweaked: multiples of 0.5
-- between 0.5 and 5 inclusive. Any other value throws. Never pass anything
-- outside this list.
local MONITOR_SCALES = { 0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 3.5, 4.0, 4.5, 5.0 }
local DEFAULT_MONITOR_SCALE = 0.5

-- The version of the code that is running. Must match version.txt in the repo
-- root, which is what the installed program compares itself against.
local VERSION = "3.4"

-- Where the published version string lives. One short GET; the installer reads
-- the same file so the two can never disagree about what is current.
local VERSION_URL =
    "https://raw.githubusercontent.com/AdeptusAutumn/CCAE2Autocrafter/main/version.txt"

local config = {
    items = {},
    useMonitor = false,
    monitorName = nil,
    monitorScale = DEFAULT_MONITOR_SCALE,
    startupEnabled = false,
    -- Whether the external monitor auto-rotates pages on each refresh.
    -- Defaults to true so a v2 config upgraded in place behaves like v2.
    slideshowEnabled = true,
    -- Whether to ask GitHub once at startup if a newer version exists.
    -- Default on; the Settings menu can turn it off.
    checkForUpdates = true,
    -- The version that wrote this config. Written on save so a future version
    -- can tell what it is upgrading from, and detect breaking changes.
    version = VERSION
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

-- The version recorded in the config that was just loaded, or nil when the
-- config predates the version field entirely. Drives the write-back below, and
-- is exposed so a later release can detect breaking changes and explain them:
-- "your config was written by 3.1, which is older than 4.0 ...".
local previousVersion = nil

-- Public: the version that wrote the config when it was loaded, or nil if it had
-- no version field. Read once at module load time.
local function getLoadedVersion()
    return previousVersion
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

    local loadedOk = false

    if ok and type(data) == "table" then
        config = data
        loadedOk = true

        if type(data.version) == "string" then
            previousVersion = data.version
        end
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

    if config.checkForUpdates == nil then
        config.checkForUpdates = true
    end

    -- Record which version last saved this config. A config written by v2 or
    -- earlier has no version field; that is expected, not an error.
    config.version = VERSION

    -- Persist the upgrade now rather than waiting for the next unrelated save,
    -- so the installer's version check does not keep reporting an update that
    -- has already been applied. Only done when the file parsed cleanly: writing
    -- after a failed parse would replace the user's items with defaults.
    if loadedOk and previousVersion ~= VERSION then
        saveConfig()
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
    CRAFT_JOB_TIMEOUT = CRAFT_JOB_TIMEOUT,
    CRAFT_JOB_POLL_INTERVAL = CRAFT_JOB_POLL_INTERVAL,
    CRAFT_INFLIGHT_TIMEOUT = CRAFT_INFLIGHT_TIMEOUT,
    CRAFT_RETRY_BASE = CRAFT_RETRY_BASE,
    CRAFT_RETRY_CAP = CRAFT_RETRY_CAP,
    VERSION = VERSION,
    VERSION_URL = VERSION_URL,
    MONITOR_SCALES = MONITOR_SCALES,
    DEFAULT_MONITOR_SCALE = DEFAULT_MONITOR_SCALE,
    config = config,
    saveConfig = saveConfig,
    loadConfig = loadConfig,
    normalizeMonitorScale = normalizeMonitorScale,
    cycleMonitorScale = cycleMonitorScale,
    getLoadedVersion = getLoadedVersion
}
