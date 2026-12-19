--[[
    AE2 Auto Stock Crafter v3.3
    Module: autocrafter.peripheral

    External monitor discovery and initialisation. This is the only module that
    owns the live `extMonitor` handle.

    Why a separate module: `findExternalMonitor`/`initMonitor` were unassigned
    in V3_SPEC.md §4. They are peripheral-side (not GUI, not crafting logic), so
    they live here rather than in bridge.lua to keep "peripherals" and "ME
    queries" separate concerns.

    Target: Lua 5.1 (CC:Tweaked 1.20.1)
]]

local configModule = require("autocrafter.config")
local config = configModule.config
local saveConfig = configModule.saveConfig

-- The live monitor handle (wrapped peripheral) or nil.
local extMonitor = nil

local function findExternalMonitor()
    if config.monitorName and peripheral.isPresent(config.monitorName) then
        if peripheral.getType(config.monitorName) == "monitor" then
            local m = peripheral.wrap(config.monitorName)
            if m then
                return m
            end
        end
    end

    local m = peripheral.find("monitor")
    if m then
        config.monitorName = peripheral.getName(m)
        saveConfig()
        return m
    end

    return nil
end

local function initMonitor()
    if config.useMonitor then
        extMonitor = findExternalMonitor()
        if extMonitor then
            -- Normalize first: a config written by v2 (or hand-edited) may hold
            -- a value setTextScale rejects, and it throws rather than clamping.
            -- gui/monitor.lua normalizes too, so both paths agree.
            pcall(extMonitor.setTextScale,
                configModule.normalizeMonitorScale(config.monitorScale))
            pcall(extMonitor.clear)
            pcall(extMonitor.setCursorPos, 1, 1)
        end
    else
        if extMonitor then
            pcall(extMonitor.clear)
        end
        extMonitor = nil
    end
end

-- Accessors. `extMonitor` is module state, so callers go through these rather
-- than closing over a stale local.
local function getMonitor()
    return extMonitor
end

local function setMonitor(m)
    extMonitor = m
end

-- True when the current monitor supports colour. Per V3_SPEC.md §5.4 this is
-- also the touch-capability test: only Advanced Monitors are colour monitors.
local function isTouchCapable(m)
    m = m or extMonitor
    if not m then
        return false
    end
    local ok, colour = pcall(m.isColor)
    return ok and colour == true
end

-- Applies the configured text scale to the current monitor, if any. Wrapped in
-- pcall because setTextScale throws for illegal values.
local function applyMonitorScale()
    if not extMonitor then
        return false
    end
    local scale = configModule.normalizeMonitorScale(config.monitorScale)
    return pcall(extMonitor.setTextScale, scale)
end

return {
    findExternalMonitor = findExternalMonitor,
    initMonitor = initMonitor,
    getMonitor = getMonitor,
    setMonitor = setMonitor,
    isTouchCapable = isTouchCapable,
    applyMonitorScale = applyMonitorScale
}
