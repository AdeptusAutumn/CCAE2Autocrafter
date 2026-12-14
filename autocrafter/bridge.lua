--[[
    AE2 Auto Stock Crafter v3.1
    Module: autocrafter.bridge

    ME Bridge detection (with the fatal "no bridge" screen) and every direct
    Advanced Peripherals ME Bridge query. No crafting policy lives here — that is
    autocrafter.logic.

    Target: Lua 5.1 (CC:Tweaked 1.20.1)
]]

local util = require("autocrafter.util")

local safeCall = util.safeCall

-- The wrapped ME Bridge peripheral, resolved once at startup by findBridge().
local bridge = nil

-- Locates the ME Bridge. Returns the handle, or nil after drawing the fatal
-- screen. The caller (autocraftermain.lua) is responsible for exiting.
local function findBridge()
    bridge = peripheral.find("meBridge")

    if bridge then
        return bridge
    end

    term.clear()
    term.setCursorPos(1, 1)

    print("ERROR")
    print()
    print("No ME Bridge found.")
    print()
    print("Make sure:")
    print("  1. The Advanced Peripherals")
    print("     ME Bridge is connected.")
    print("  2. The bridge is connected")
    print("     to your AE2 network.")
    print("  3. The computer can see it.")
    print()
    print("Expected peripheral:")
    print("  meBridge")
    print()
    print("Press any key to exit.")

    os.pullEvent("key")

    return nil
end

local function getBridge()
    return bridge
end

-- Builds an AE2 item filter. Prefers fingerprint; falls back to name (+nbt).
local function makeItemFilter(item, count)
    local filter = {}

    if item.fingerprint then
        filter.fingerprint = item.fingerprint
    else
        filter.name = item.name

        if item.nbt then
            filter.nbt = item.nbt
        end
    end

    if count then
        filter.count = count
    end

    return filter
end

-- Identity comparison for AE2 items across the craftable list and the config.
local function sameItem(a, b)
    if a.fingerprint and b.fingerprint then
        return a.fingerprint == b.fingerprint
    end

    if a.name ~= b.name then
        return false
    end

    return (a.nbt or "") == (b.nbt or "")
end

local function getCraftableItems()
    local ok, result, err = safeCall(bridge.listCraftableItems)

    if not ok then
        return nil, tostring(result)
    end

    if not result then
        return nil, tostring(err or "Unknown ME Bridge error.")
    end

    return result
end

local function getItemInfo(item)
    local filter = makeItemFilter(item)

    local ok, result, err = safeCall(bridge.getItem, filter)

    if not ok then
        return nil, tostring(result)
    end

    if not result then
        return nil, tostring(err or "Item not found.")
    end

    return result
end

-- Returns (cpuFree, hasAnyCpu). If the CPU list cannot be queried we optimistically
-- report both true so a transient failure never blocks a crafting attempt.
local function hasAvailableCraftingCPU()
    local ok, cpus = safeCall(bridge.getCraftingCPUs)
    if not ok or type(cpus) ~= "table" then
        return true, true
    end

    if #cpus == 0 then
        return false, false
    end

    for _, cpu in ipairs(cpus) do
        if not cpu.isBusy then
            return true, true
        end
    end

    return false, true
end

return {
    findBridge = findBridge,
    getBridge = getBridge,
    makeItemFilter = makeItemFilter,
    sameItem = sameItem,
    getCraftableItems = getCraftableItems,
    getItemInfo = getItemInfo,
    hasAvailableCraftingCPU = hasAvailableCraftingCPU
}
