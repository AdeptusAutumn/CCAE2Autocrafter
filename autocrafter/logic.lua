--[[
    AE2 Auto Stock Crafter v3.1
    Module: autocrafter.logic

    Stock/crafting policy: status evaluation, craft decisions, monitor ordering
    and state labels. Depends on bridge for all ME access.

    Target: Lua 5.1 (CC:Tweaked 1.20.1)
]]

local configModule = require("autocrafter.config")
local bridgeModule = require("autocrafter.bridge")
local util = require("autocrafter.util")

local config = configModule.config
local safeCall = util.safeCall
local formatNumber = util.formatNumber
local getItemMin = util.getItemMin
local getItemMax = util.getItemMax

local bridge = bridgeModule.getBridge
local makeItemFilter = bridgeModule.makeItemFilter
local sameItem = bridgeModule.sameItem
local getItemInfo = bridgeModule.getItemInfo
local hasAvailableCraftingCPU = bridgeModule.hasAvailableCraftingCPU

-- Alphabetical, case-insensitive.
local function sortItems(items)
    table.sort(items, function(a, b)
        local an = tostring(a.displayName or a.name or "")
        local bn = tostring(b.displayName or b.name or "")

        return an:lower() < bn:lower()
    end)
end

local function findConfiguredItem(item)
    for index, configured in ipairs(config.items) do
        if sameItem(configured, item) then
            return index, configured
        end
    end

    return nil
end

-- Current stock + craftability for one configured item.
local function getStatus(item)
    local info, err = getItemInfo(item)

    if not info then
        local filter = makeItemFilter(item)
        local okCraftable, isCraftable = safeCall(bridge().isItemCraftable, filter)
        local okCrafting, isCrafting = safeCall(bridge().isItemCrafting, filter)

        if okCraftable and isCraftable then
            return {
                amount = 0,
                craftable = true,
                crafting = (okCrafting and isCrafting == true) or false,
                error = nil
            }
        end

        return {
            amount = 0,
            craftable = false,
            crafting = false,
            error = err
        }
    end

    local filter = makeItemFilter(item)
    local okCrafting, crafting = safeCall(bridge().isItemCrafting, filter)
    if not okCrafting then
        crafting = false
    end

    local isCraftable = info.isCraftable == true
    if not isCraftable then
        local okCraft, craftCheck = safeCall(bridge().isItemCraftable, filter)
        if okCraft and craftCheck == true then
            isCraftable = true
        end
    end

    return {
        amount = tonumber(info.amount) or 0,
        craftable = isCraftable,
        crafting = crafting == true,
        error = nil
    }
end

-- Requests a craft and verifies that it actually started.
-- Returns (ok, err, errType).
local function tryCraft(item, amount, prevAmount)
    -- First check if there is at least one free crafting CPU
    local cpuFree, hasAnyCpu = hasAvailableCraftingCPU()
    if not hasAnyCpu then
        return false, "No Crafting CPU in network", "no_cpu"
    elseif not cpuFree then
        return false, "All Crafting CPUs busy", "cpu_busy"
    end

    local filter = makeItemFilter(item, amount)

    local ok, success, err = safeCall(bridge().craftItem, filter)

    if not ok then
        return false, tostring(success), "craft_failed"
    end

    if not success then
        return false, tostring(err or "Crafting request failed."), "craft_failed"
    end

    -- In Advanced Peripherals 0.7 on 1.20.1, bridge.craftItem(filter) returns true
    -- immediately when calculation starts, and AE2 only submits the job if
    -- job.simulation() is false (all ingredients available).
    -- Wait briefly for calculation to finish and verify whether the job actually
    -- started on a CPU or already completed instantaneously.
    sleep(configModule.CRAFT_VERIFY_DELAY)

    local okCrafting, isNowCrafting = safeCall(bridge().isItemCrafting, makeItemFilter(item))
    if okCrafting and isNowCrafting == true then
        return true, nil, nil
    end

    -- Check if the craft completed very quickly (stock increased)
    local afterInfo = getItemInfo(item)
    local afterAmount = afterInfo and (tonumber(afterInfo.amount) or 0) or 0
    if afterAmount > (prevAmount or 0) then
        return true, nil, nil
    end

    -- Re-check CPUs in case another job took the last CPU
    local stillFree = hasAvailableCraftingCPU()
    if not stillFree then
        return false, "All Crafting CPUs busy", "cpu_busy"
    end

    -- Calculation finished in simulation mode -> missing ingredients or resources
    return false, "Missing ingredients / resources", "missing_ingredients"
end

-- Monitor ordering.
-- Priority: 1 crafting, 2 error, 3 below min, 4 stocked. Ties alphabetical.
local function getSortedMonitorIndices(statuses)
    local sortedIndices = {}

    for index, item in ipairs(config.items) do
        if item.enabled ~= false and statuses[index] then
            table.insert(sortedIndices, index)
        end
    end

    local function getPriority(status, item)
        if status.crafting or status.justStarted then
            return 1
        elseif status.error then
            return 2
        elseif status.amount < getItemMin(item) then
            return 3
        else
            return 4
        end
    end

    table.sort(sortedIndices, function(a, b)
        local itemA = config.items[a]
        local itemB = config.items[b]
        local pa = getPriority(statuses[a], itemA)
        local pb = getPriority(statuses[b], itemB)

        if pa ~= pb then
            return pa < pb
        end

        local nameA = tostring(itemA.displayName or itemA.name or ""):lower()
        local nameB = tostring(itemB.displayName or itemB.name or ""):lower()
        return nameA < nameB
    end)

    return sortedIndices
end

-- Returns (label, color) for the monitor state column.
local function getItemStateLabel(status, item)
    if status.crafting then
        return "CRAFTING", colors.cyan
    elseif status.justStarted then
        return "CRAFTING (" .. formatNumber(status.requested or 0) .. ")", colors.cyan
    elseif status.error then
        if status.errorType == "missing_ingredients" then
            return "MISSING ITEMS", colors.red
        elseif status.errorType == "cpu_busy" then
            return "WAITING CPU", colors.orange
        elseif status.errorType == "no_cpu" then
            return "NO CPU", colors.red
        else
            return "CRAFT FAILED", colors.red
        end
    elseif not status.craftable then
        return "NO PATTERN", colors.red
    elseif status.amount < getItemMin(item) then
        return "LOW STOCK", colors.yellow
    else
        return "OK", colors.lime
    end
end

-- Full status pass over every enabled item, requesting crafts as needed.
-- `lastFailures` is a caller-owned table used to suppress duplicate error noise.
local function pollAllItems(lastFailures)
    local statuses = {}

    for index, item in ipairs(config.items) do
        if item.enabled ~= false then
            local status = getStatus(item)
            statuses[index] = status

            local minThresh = getItemMin(item)
            local maxThresh = getItemMax(item)

            if status.crafting then
                -- Currently crafting: clear any previous failure record
                lastFailures[index] = nil
            elseif status.amount >= minThresh then
                -- Stock is healthy: clear any previous failure record
                lastFailures[index] = nil
            elseif status.error == nil and status.craftable and not status.crafting then
                local amountToCraft = maxThresh - status.amount

                if amountToCraft > 0 then
                    local success, err, errType = tryCraft(item, amountToCraft, status.amount)

                    status.requested = amountToCraft

                    if success then
                        status.justStarted = true
                        status.crafting = true
                        lastFailures[index] = nil
                    else
                        status.error = err
                        status.errorType = errType or "craft_failed"
                        lastFailures[index] = {
                            error = status.error,
                            errorType = status.errorType
                        }
                    end
                end
            end
        end
    end

    return statuses
end

return {
    sortItems = sortItems,
    findConfiguredItem = findConfiguredItem,
    getStatus = getStatus,
    tryCraft = tryCraft,
    getSortedMonitorIndices = getSortedMonitorIndices,
    getItemStateLabel = getItemStateLabel,
    pollAllItems = pollAllItems
}
