--[[
    AE2 Auto Stock Crafter v3.4
    Module: autocrafter.bridge

    ME Bridge detection (with the fatal "no bridge" screen) and every direct
    Advanced Peripherals ME Bridge query. No crafting policy lives here — that is
    autocrafter.logic.

    Supports both ME Bridge API generations:

      Advanced Peripherals 0.7            Advanced Peripherals 0.8
      ------------------------            ------------------------
      peripheral type "meBridge"          peripheral type "me_bridge"
      listCraftableItems()                getCraftableItems(filter)
      isItemCraftable(filter)             isCraftable(filter)
      isItemCrafting(filter)              isCrafting(filter)
      craftItem(filter) -> boolean        craftItem(filter) -> job object
      stack.amount                        stack.count
      filter.fingerprint                  filter.nbtHash (stack.nbt)

    Which generation is in use is detected once from the peripheral's methods,
    never from a version string, so 0.8 dev builds that shuffle functions still
    work as long as the bridge is recognisable at all.

    Target: Lua 5.1 (CC:Tweaked 1.20.1 / 1.21.1)
]]

local util = require("autocrafter.util")

local safeCall = util.safeCall

-- The wrapped ME Bridge peripheral, resolved once at startup by findBridge().
local bridge = nil

-- "0.8" or "0.7"; set by findBridge(). See the header table.
local api = "0.7"

-- 0.8 renamed every AP peripheral to snake_case. The old camelCase name is
-- tried second so a 1.20.1 modpack still running 0.7 keeps working.
local BRIDGE_TYPES = { "me_bridge", "meBridge" }

-- 0.8 renamed the crafting/query functions. Detected by presence, not by mod
-- version, because dev builds have moved methods between alphas.
local function detectApi(handle)
    if type(handle.isCraftable) == "function"
        or type(handle.getCraftableItems) == "function"
    then
        return "0.8"
    end

    return "0.7"
end

-- Locates the ME Bridge. Returns the handle, or nil after drawing the fatal
-- screen. The caller (autocraftermain.lua) is responsible for exiting.
local function findBridge()
    bridge = nil

    for _, name in ipairs(BRIDGE_TYPES) do
        local found = peripheral.find(name)

        if found then
            bridge = found
            break
        end
    end

    if bridge then
        -- 0.8: a peripheral disabled in the Advanced Peripherals config still
        -- wraps successfully, but it only exposes peripheralDisabled(). Calling
        -- anything else errors, so catch it here instead of at the first query.
        if bridge.peripheralDisabled then
            term.clear()
            term.setCursorPos(1, 1)

            print("ERROR")
            print()
            print("The ME Bridge is disabled in the")
            print("Advanced Peripherals configuration.")
            print()
            print("Enable it in the mod config and")
            print("restart the computer.")
            print()
            print("Press any key to exit.")

            os.pullEvent("key")

            bridge = nil
            return nil
        end

        api = detectApi(bridge)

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
    print("  me_bridge  (Advanced Peripherals 0.8)")
    print("  meBridge   (Advanced Peripherals 0.7)")
    print()
    print("Press any key to exit.")

    os.pullEvent("key")

    return nil
end

local function getBridge()
    return bridge
end

-- Public: "0.8" or "0.7", for startup logging and debugging.
local function getApiVersion()
    return api
end

-- 0.8 item stacks carry their size in `count`; 0.7 used `amount`. Mirror the
-- one onto the other so the rest of the program only has to read `amount`.
local function normalizeStack(item)
    if type(item) ~= "table" then
        return item
    end

    if item.amount == nil and item.count ~= nil then
        item.amount = item.count
    elseif item.count == nil and item.amount ~= nil then
        item.count = item.amount
    end

    -- 0.8 leaves `nbt` unset for items with no components, but its own filter
    -- compares against FingerprintUtil.hashOrEmpty(), which is "" for exactly
    -- that case. Recording "" keeps "plain item" distinct from "we do not know
    -- this item's NBT" (a config entry migrated from 0.7).
    if api == "0.8" and item.nbt == nil then
        item.nbt = ""
    end

    return item
end

-- Builds an AE2 item filter in the shape the detected bridge understands.
-- 0.8 filters are { name, nbtHash, count }; 0.7 filters are
-- { fingerprint } or { name, nbt }, plus count.
local function makeItemFilter(item, count)
    local filter = {}

    if item.name then
        filter.name = item.name
    end

    if api == "0.8" then
        -- item.nbt is 0.8's component hash (the same value the bridge compares
        -- against nbtHash). Only strings are accepted: a config entry written
        -- under 0.7 stores `nbt` as an NBT table, which would make getString()
        -- throw on the Java side.
        if type(item.nbt) == "string" then
            filter.nbtHash = item.nbt
        end
    else
        if item.fingerprint then
            filter.fingerprint = item.fingerprint
        elseif item.nbt ~= nil then
            filter.nbt = item.nbt
        end
    end

    if count then
        filter.count = count
    end

    return filter
end

-- Identity comparison for AE2 items across the craftable list and the config.
--
-- Nicknames that are no longer available (0.7 `fingerprint`, or `nbt` on a
-- config entry saved before 0.8) simply fall back to matching by name, so an
-- existing autocrafter.cfg keeps working after the mod update.
local function sameItem(a, b)
    if a.name ~= b.name then
        return false
    end

    -- 0.8 hashes are strings; 0.7 stored `nbt` as a table, so only strings are
    -- comparable across both generations.
    local aHash = type(a.nbt) == "string" and a.nbt or nil
    local bHash = type(b.nbt) == "string" and b.nbt or nil

    if aHash ~= nil and bHash ~= nil then
        return aHash == bHash
    end

    if aHash == nil and bHash == nil and a.fingerprint and b.fingerprint then
        return a.fingerprint == b.fingerprint
    end

    -- One side has no NBT information at all: name is the best key left.
    return true
end

local function getCraftableItems()
    local ok, result, err

    if api == "0.8" then
        -- getCraftableItems takes an optional filter table; an empty table
        -- means "everything craftable".
        ok, result, err = safeCall(bridge.getCraftableItems, {})
    else
        ok, result, err = safeCall(bridge.listCraftableItems)
    end

    if not ok then
        return nil, tostring(result)
    end

    if type(result) ~= "table" then
        return nil, tostring(err or result or "Unknown ME Bridge error.")
    end

    for _, item in ipairs(result) do
        normalizeStack(item)
    end

    return result
end

local function getItemInfo(item)
    local filter = makeItemFilter(item)

    local ok, result, err = safeCall(bridge.getItem, filter)

    if not ok then
        return nil, tostring(result)
    end

    if type(result) ~= "table" then
        return nil, tostring(err or result or "Item not found.")
    end

    return normalizeStack(result)
end

-- True/false when the bridge answered, nil when it could not.
local function isCraftable(item)
    local method = (api == "0.8") and bridge.isCraftable or bridge.isItemCraftable

    if type(method) ~= "function" then
        return nil
    end

    local ok, result = safeCall(method, makeItemFilter(item))

    if not ok then
        return nil, tostring(result)
    end

    return result == true
end

-- True/false when the bridge answered, nil when it could not. Returning nil
-- rather than false matters: "nothing is crafting this" and "the bridge could
-- not tell us" must not be treated the same, or one failed query re-requests a
-- craft that is already running.
local function isCrafting(item)
    local method = (api == "0.8") and bridge.isCrafting or bridge.isItemCrafting

    if type(method) ~= "function" then
        return nil
    end

    local ok, result = safeCall(method, makeItemFilter(item))

    if not ok then
        return nil, tostring(result)
    end

    return result == true
end

-- Schedules a craft. Mirrors safeCall's shape:
--   ok = false      -> the peripheral call itself threw; result is the message
--   ok = true       -> result is the raw bridge return: a job object (0.8), a
--                      boolean (0.7), or nil with err set on refusal
local function craftItem(item, count)
    local filter = makeItemFilter(item, count)

    local ok, result, err = safeCall(bridge.craftItem, filter)

    if not ok then
        return false, tostring(result)
    end

    return true, result, err
end

-- Reads a 0.8 crafting job object. Every probe is optional: method names have
-- moved between 0.8 alphas, so a missing or throwing accessor is treated as
-- "not known" rather than an error.
--
-- Returns: state, debugMessage, missingItems
--   state is one of "started", "done", "canceled", "error", "pending".
local function probeCraftJob(job)
    local function call(name)
        local method = job[name]

        if type(method) ~= "function" then
            return nil
        end

        local ok, value = pcall(method)

        if not ok then
            return nil
        end

        return value
    end

    -- CC:T sends Java `false` as Lua false, but a future bridge change could
    -- send nil; nil is never treated as true, and false/nil both mean "no".
    local function truthy(value)
        return value == true
    end

    local debugMessage = call("getDebugMessage")

    if truthy(call("isCanceled")) then
        return "canceled", debugMessage
    end

    if truthy(call("hasErrorOccurred"))
        or truthy(call("isCalculationNotSuccessful"))
    then
        return "error", debugMessage, call("getMissingItems")
    end

    -- Done has to be checked before started: BasicCraftJob leaves
    -- startedCrafting true after the job finishes, so a completed job keeps
    -- reporting "started" and the caller would hold the item as in-flight
    -- until its timeout instead of releasing it.
    if truthy(call("isDone")) then
        return "done", debugMessage
    end

    if truthy(call("isCraftingStarted")) then
        return "started", debugMessage
    end

    -- Still calculating (or no usable accessor answered).
    return "pending", debugMessage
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
        if cpu.isBusy == false or cpu.isBusy == nil then
            return true, true
        end
    end

    return false, true
end

return {
    findBridge = findBridge,
    getBridge = getBridge,
    getApiVersion = getApiVersion,
    makeItemFilter = makeItemFilter,
    sameItem = sameItem,
    getCraftableItems = getCraftableItems,
    getItemInfo = getItemInfo,
    isCraftable = isCraftable,
    isCrafting = isCrafting,
    craftItem = craftItem,
    probeCraftJob = probeCraftJob,
    hasAvailableCraftingCPU = hasAvailableCraftingCPU
}
