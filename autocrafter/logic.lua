--[[
    AE2 Auto Stock Crafter v3.3
    Module: autocrafter.logic

    Stock/crafting policy: status evaluation, craft decisions, monitor ordering
    and state labels. Depends on bridge for all ME access.

    Target: Lua 5.1 (CC:Tweaked 1.20.1)
]]

local configModule = require("autocrafter.config")
local bridgeModule = require("autocrafter.bridge")
local util = require("autocrafter.util")

local config = configModule.config
local formatNumber = util.formatNumber
local getItemMin = util.getItemMin
local getItemMax = util.getItemMax

local sameItem = bridgeModule.sameItem
local getItemInfo = bridgeModule.getItemInfo
local isCraftable = bridgeModule.isCraftable
local isCrafting = bridgeModule.isCrafting
local craftItem = bridgeModule.craftItem
local probeCraftJob = bridgeModule.probeCraftJob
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
        -- Not stored right now. It may still be craftable on demand, which is
        -- the whole point of an auto-stocker: 0.8 returns nil for anything the
        -- network holds zero of.
        local craftable = isCraftable(item) == true

        if craftable then
            return {
                amount = 0,
                craftable = true,
                crafting = isCrafting(item) == true,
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

    local crafting = isCrafting(item) == true

    -- 0.8 stamps isCraftable onto the stack itself; 0.7 does not, so fall back
    -- to asking the bridge directly.
    local craftable = info.isCraftable == true

    if not craftable then
        craftable = isCraftable(item) == true
    end

    return {
        amount = tonumber(info.amount) or 0,
        craftable = craftable,
        crafting = crafting,
        error = nil
    }
end

-- Requests a craft and verifies that it actually started.
-- Returns (ok, err, errType).
--
-- Both API generations calculate asynchronously, so a successful call only
-- means "job accepted". Whether it really started is confirmed below.
local function tryCraft(item, amount, prevAmount)
    -- First check if there is at least one free crafting CPU
    local cpuFree, hasAnyCpu = hasAvailableCraftingCPU()
    if not hasAnyCpu then
        return false, "No Crafting CPU in network", "no_cpu"
    elseif not cpuFree then
        return false, "All Crafting CPUs busy", "cpu_busy"
    end

    local ok, job, err = craftItem(item, amount)

    if not ok then
        return false, tostring(job), "craft_failed"
    end

    -- 0.7 returns a plain boolean; 0.8 returns a job object.
    local isJobObject = type(job) == "table"

    if not isJobObject and job ~= true then
        return false, tostring(err or "Crafting request failed."), "craft_failed"
    end

    -- 0.8: the job object reports its own state. Watch it until it either
    -- starts, fails, or the timeout runs out, so a slow background calculation
    -- is not mistaken for missing ingredients (which would re-request the same
    -- craft on every poll).
    if isJobObject then
        local waited = 0

        while true do
            local state, debugMessage = probeCraftJob(job)

            if state == "started" or state == "done" then
                return true, nil, nil
            end

            if state == "canceled" then
                return false, "Crafting job was canceled", "craft_failed"
            end

            if state == "error" then
                local message = tostring(debugMessage or "")

                if message:find("MISSING", 1, true) then
                    return false, "Missing ingredients / resources", "missing_ingredients"
                elseif message:find("CPU", 1, true) then
                    return false, "All Crafting CPUs busy", "cpu_busy"
                end

                return false, "Crafting request failed: " .. message, "craft_failed"
            end

            -- Still calculating. Trust the accepted job rather than guess: the
            -- next poll re-checks stock and crafting state, and reporting an
            -- error here would queue a duplicate request.
            if waited >= configModule.CRAFT_JOB_TIMEOUT then
                return true, nil, nil
            end

            sleep(configModule.CRAFT_JOB_POLL_INTERVAL)
            waited = waited + configModule.CRAFT_JOB_POLL_INTERVAL
        end
    end

    -- 0.7 returns true as soon as calculation starts. AE2 only submits the job
    -- if job.simulation() is false (all ingredients available), so wait briefly
    -- and verify whether it actually started or already completed.
    sleep(configModule.CRAFT_VERIFY_DELAY)

    local crafting = isCrafting(item)
    if crafting == true then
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

    -- Calculation finished without starting a job -> missing ingredients.
    return false, "Missing ingredients / resources", "missing_ingredients"
end

-- Monitor ordering.
-- Priority: 1 crafting, 2 error/no-pattern, 3 below min, 4 stocked.
-- Ties alphabetical.
--
-- Exported along with PRIORITY_OK so gui/monitor.lua can place the divider in
-- front of the first stocked item using the same rule the sort uses. A second
-- copy of this predicate in the renderer would drift the moment either side is
-- changed, and the divider would end up labelling the wrong group.
local PRIORITY_CRAFTING = 1
local PRIORITY_ERROR = 2
local PRIORITY_LOW = 3
local PRIORITY_OK = 4

-- An item with no pattern is not "stocked" even when it is over the minimum:
-- getItemStateLabel calls it NO PATTERN in red and the summary counts it under
-- Err:, so grouping it with the OK items would put a red label below the
-- divider and contradict both.
local function getMonitorPriority(status, item)
    if status.crafting or status.justStarted then
        return PRIORITY_CRAFTING
    elseif status.error or not status.craftable then
        return PRIORITY_ERROR
    elseif status.amount < getItemMin(item) then
        return PRIORITY_LOW
    else
        return PRIORITY_OK
    end
end

local function getSortedMonitorIndices(statuses)
    local sortedIndices = {}

    for index, item in ipairs(config.items) do
        if item.enabled ~= false and statuses[index] then
            table.insert(sortedIndices, index)
        end
    end

    table.sort(sortedIndices, function(a, b)
        local itemA = config.items[a]
        local itemB = config.items[b]
        local pa = getMonitorPriority(statuses[a], itemA)
        local pb = getMonitorPriority(statuses[b], itemB)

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
    getMonitorPriority = getMonitorPriority,
    PRIORITY_OK = PRIORITY_OK,
    getItemStateLabel = getItemStateLabel,
    pollAllItems = pollAllItems
}
