--[[
    AE2 Auto Stock Crafter v3.4
    Module: autocrafter.gui.items

    The three item-list screens: add, remove, edit. Each keeps its own short-lived
    event loop (as in v2). Paging goes through gui/common's pager, and the S/C
    search is shared between add and remove.

    Target: Lua 5.1 (CC:Tweaked 1.20.1)
]]

local configModule = require("autocrafter.config")
local bridgeModule = require("autocrafter.bridge")
local logic = require("autocrafter.logic")
local util = require("autocrafter.util")
local ui = require("autocrafter.gui.common")

local config = configModule.config
local saveConfig = configModule.saveConfig

local formatNumber = util.formatNumber
local truncate = util.truncate
local getItemMin = util.getItemMin
local getItemMax = util.getItemMax

local header = ui.header
local pause = ui.pause
local askNumber = ui.askNumber
local askConfirm = ui.askConfirm
local flushCharEvents = ui.flushCharEvents
local pageDelta = ui.pageDelta
local clampWindow = ui.clampWindow
local stepPage = ui.stepPage
local pageLabel = ui.pageLabel
local filterList = ui.filterList
local promptSearch = ui.promptSearch
local searchStatusLine = ui.searchStatusLine
local getMenuPageSize = ui.getMenuPageSize
local getWidth = ui.getWidth

local items = {}

------------------------------------------------------------
-- NEW ITEM THRESHOLDS
------------------------------------------------------------

local function configureNewItem(item)
    header("CONFIGURE ITEM")

    print("Item: " .. (item.displayName or item.name))
    print("Have: " .. formatNumber(item.amount or 0))
    print()

    local minThreshold = askNumber("Minimum stock threshold", 0)

    print()
    local maxThreshold = askNumber("Maximum stock threshold", minThreshold)

    if maxThreshold < minThreshold then
        print()
        print("Note: Max < Min. Setting Max = " .. formatNumber(minThreshold))
        maxThreshold = minThreshold
    end

    local entry = {
        name = item.name,
        displayName = item.displayName or item.name,
        -- CC:T's NBT hash. Present in both AP generations and the only key
        -- 0.8 filters accept; 0.8 dropped `fingerprint` entirely.
        nbt = item.nbt,
        minThreshold = minThreshold,
        maxThreshold = maxThreshold,
        threshold = minThreshold,
        enabled = true
    }

    table.insert(config.items, entry)
    saveConfig()

    print()
    print("Item added:")
    print("  " .. (entry.displayName or entry.name))
    print("  Min " .. formatNumber(minThreshold) .. " / Max " .. formatNumber(maxThreshold))
    pause()
end

------------------------------------------------------------
-- ADD ITEM
------------------------------------------------------------

local function addItem()
    header("ADD CRAFTABLE ITEM")
    print("Loading craftable items from AE2...")

    local craftables, err = bridgeModule.getCraftableItems()

    if not craftables then
        header("ERROR")
        print(err)
        pause()
        return
    end

    logic.sortItems(craftables)

    local search = ""
    local selected = 1
    local offset = 0

    while true do
        local filtered = filterList(craftables, search)

        header("ADD CRAFTABLE ITEM")
        print(searchStatusLine(search, #filtered))
        print("----------------------------------------")

        if #filtered == 0 then
            print("No matching craftable items.")
            print()
            print("S: Search  |  C: Clear search  |  Q: Back")

            local _, key = os.pullEvent("key")

            if key == keys.q or key == keys.escape then
                flushCharEvents()
                return
            elseif key == keys.c then
                flushCharEvents()
                search = ""
                selected = 1
                offset = 0
            elseif key == keys.s then
                flushCharEvents()
                search = promptSearch("SEARCH CRAFTABLE ITEMS", search)
                selected = 1
                offset = 0
            end
        else
            local pageSize = getMenuPageSize()

            local maxOffset, visibleCount
            selected, offset, maxOffset, visibleCount =
                clampWindow(selected, offset, #filtered, pageSize)

            for i = 1, visibleCount do
                local index = offset + i
                local item = filtered[index]

                if item then
                    local prefix = (index == selected) and "> " or "  "
                    local configuredMark = logic.findConfiguredItem(item) and "* " or ""
                    local amountStr = "(" .. formatNumber(item.amount or 0) .. ")"
                    local maxNameLen = math.max(10, getWidth() - #prefix - #configuredMark - #amountStr - 2)
                    local displayName = truncate(item.displayName or item.name, maxNameLen)

                    print(prefix .. configuredMark .. displayName .. " " .. amountStr)
                end
            end

            -- Pad remaining lines so footer stays fixed
            for _ = visibleCount + 1, pageSize do
                print()
            end

            local currentPage, totalPages = pageLabel(selected, #filtered, pageSize)

            print("----------------------------------------")
            print(string.format("Item %d/%d (Page %d/%d) | Left/Right", selected, #filtered, currentPage, totalPages))
            term.write("Enter:Select  S:Search  C:Clear  Q:Back")

            local _, key = os.pullEvent("key")
            local delta = pageDelta(key)

            if key == keys.up then
                selected = selected - 1
                if selected < 1 then
                    selected = #filtered
                end

            elseif key == keys.down then
                selected = selected + 1
                if selected > #filtered then
                    selected = 1
                end

            elseif delta then
                selected, offset = stepPage(selected, offset, #filtered, pageSize, delta)

            elseif key == keys.home then
                selected = 1
                offset = 0

            elseif key == keys["end"] then
                selected = #filtered

            elseif key == keys.enter then
                flushCharEvents()
                local item = filtered[selected]

                if item then
                    local existingIndex, existingItem = logic.findConfiguredItem(item)

                    if existingIndex then
                        header("ALREADY CONFIGURED")
                        print(item.displayName or item.name)
                        print()
                        print("Already in list: Min " ..
                            formatNumber(getItemMin(existingItem)) ..
                            " / Max " .. formatNumber(getItemMax(existingItem)))
                        pause()
                    else
                        configureNewItem(item)
                        -- Refresh craftable item counts after returning
                        local updated = bridgeModule.getCraftableItems()
                        if updated then
                            craftables = updated
                            logic.sortItems(craftables)
                        end
                    end
                end

            elseif key == keys.s then
                flushCharEvents()
                search = promptSearch("SEARCH CRAFTABLE ITEMS", search)
                selected = 1
                offset = 0

            elseif key == keys.c then
                flushCharEvents()
                search = ""
                selected = 1
                offset = 0

            elseif key == keys.q or key == keys.escape then
                flushCharEvents()
                return
            end
        end
    end
end

------------------------------------------------------------
-- REMOVE ITEM
------------------------------------------------------------

local function removeItem()
    if #config.items == 0 then
        header("REMOVE ITEM")
        print("There are no configured items.")
        pause()
        return
    end

    local search = ""
    local selected = 1
    local offset = 0

    while true do
        local filtered = filterList(config.items, search)

        header("REMOVE ITEM")
        print(searchStatusLine(search, #filtered))
        print("----------------------------------------")

        if #filtered == 0 then
            print("No matching configured items.")
            print()
            print("S: Search  |  C: Clear search  |  Q: Back")

            local _, key = os.pullEvent("key")

            if key == keys.q or key == keys.escape then
                flushCharEvents()
                return
            elseif key == keys.c then
                flushCharEvents()
                search = ""
                selected = 1
                offset = 0
            elseif key == keys.s then
                flushCharEvents()
                search = promptSearch("SEARCH CONFIGURED ITEMS", search)
                selected = 1
                offset = 0
            end
        else
            local pageSize = getMenuPageSize()

            local maxOffset, visibleCount
            selected, offset, maxOffset, visibleCount =
                clampWindow(selected, offset, #filtered, pageSize)

            for i = 1, visibleCount do
                local index = offset + i
                local item = filtered[index]

                if item then
                    local prefix = (index == selected) and "> " or "  "
                    local rangeStr = "[" ..
                        formatNumber(getItemMin(item)) .. "-" ..
                        formatNumber(getItemMax(item)) .. "]"
                    local maxNameLen = math.max(10, getWidth() - #prefix - #rangeStr - 2)

                    print(
                        prefix ..
                        truncate(item.displayName or item.name, maxNameLen) ..
                        " " .. rangeStr
                    )
                end
            end

            for _ = visibleCount + 1, pageSize do
                print()
            end

            local currentPage, totalPages = pageLabel(selected, #filtered, pageSize)

            print("----------------------------------------")
            print(string.format("Item %d/%d (Page %d/%d) | Left/Right", selected, #filtered, currentPage, totalPages))
            term.write("Enter:Remove  S:Search  C:Clear  Q:Back")

            local _, key = os.pullEvent("key")
            local delta = pageDelta(key)

            if key == keys.up then
                selected = selected - 1
                if selected < 1 then
                    selected = #filtered
                end

            elseif key == keys.down then
                selected = selected + 1
                if selected > #filtered then
                    selected = 1
                end

            elseif delta then
                selected, offset = stepPage(selected, offset, #filtered, pageSize, delta)

            elseif key == keys.enter then
                flushCharEvents()
                local item = filtered[selected]

                if item then
                    header("REMOVE ITEM")
                    print("Remove " .. (item.displayName or item.name) .. "?")
                    print()

                    local confirmed = askConfirm("Confirm?", false)
                    flushCharEvents()

                    if confirmed then
                        -- Search filters the view, so resolve the real index.
                        local realIndex = logic.findConfiguredItem(item)

                        if realIndex then
                            table.remove(config.items, realIndex)
                            saveConfig()

                            if #config.items == 0 then
                                return
                            end
                        end

                        selected = math.max(1, math.min(selected, #config.items))
                    end
                end

            elseif key == keys.s then
                flushCharEvents()
                search = promptSearch("SEARCH CONFIGURED ITEMS", search)
                selected = 1
                offset = 0

            elseif key == keys.c then
                flushCharEvents()
                search = ""
                selected = 1
                offset = 0

            elseif key == keys.q or key == keys.escape then
                flushCharEvents()
                return
            end
        end
    end
end

------------------------------------------------------------
-- EDIT ITEM
------------------------------------------------------------

local function editItem()
    if #config.items == 0 then
        header("EDIT ITEM")
        print("There are no configured items.")
        pause()
        return
    end

    local selected = 1
    local offset = 0

    while true do
        header("EDIT ITEM")

        local pageSize = getMenuPageSize()

        local maxOffset, visibleCount
        selected, offset, maxOffset, visibleCount =
            clampWindow(selected, offset, #config.items, pageSize)

        for i = 1, visibleCount do
            local index = offset + i
            local item = config.items[index]

            if item then
                local prefix = (index == selected) and "> " or "  "
                local state = (item.enabled == false) and "OFF" or "ON"
                local suffix = " [" ..
                    formatNumber(getItemMin(item)) .. "-" ..
                    formatNumber(getItemMax(item)) .. "] " .. state
                local maxNameLen = math.max(10, getWidth() - #prefix - #suffix - 1)

                print(
                    prefix ..
                    truncate(item.displayName or item.name, maxNameLen) ..
                    suffix
                )
            end
        end

        for _ = visibleCount + 1, pageSize do
            print()
        end

        local currentPage, totalPages = pageLabel(selected, #config.items, pageSize)

        print("----------------------------------------")
        print(string.format("Item %d/%d (Page %d/%d) | Left/Right", selected, #config.items, currentPage, totalPages))
        term.write("Enter: Edit  |  T: Toggle  |  Q/Esc: Back")

        local _, key = os.pullEvent("key")
        local delta = pageDelta(key)

        if key == keys.up then
            selected = selected - 1
            if selected < 1 then
                selected = #config.items
            end

        elseif key == keys.down then
            selected = selected + 1
            if selected > #config.items then
                selected = 1
            end

        elseif delta then
            selected, offset = stepPage(selected, offset, #config.items, pageSize, delta)

        elseif key == keys.t then
            flushCharEvents()
            local item = config.items[selected]
            if item then
                item.enabled = (item.enabled == false)
                saveConfig()
            end

        elseif key == keys.enter then
            flushCharEvents()
            local item = config.items[selected]

            header("EDIT ITEM")

            print("Item: " .. (item.displayName or item.name))
            print("Current Min: " .. formatNumber(getItemMin(item)))
            print("Current Max: " .. formatNumber(getItemMax(item)))
            print()

            local newMin = askNumber("New minimum threshold", getItemMin(item))
            print()
            local newMax = askNumber("New maximum threshold", math.max(newMin, getItemMax(item)))

            if newMax < newMin then
                print()
                print("Note: Max < Min. Setting Max = " .. formatNumber(newMin))
                newMax = newMin
            end

            item.minThreshold = newMin
            item.maxThreshold = newMax
            item.threshold = newMin

            print()
            print("Enabled: " .. (item.enabled == false and "NO" or "YES"))
            print("Press E to toggle enabled status, or Enter to keep.")

            local _, editKey = os.pullEvent("key")
            flushCharEvents()

            if editKey == keys.e then
                item.enabled = (item.enabled == false)
            end

            saveConfig()

        elseif key == keys.q or key == keys.escape then
            flushCharEvents()
            return
        end
    end
end

items.configureNewItem = configureNewItem
items.addItem = addItem
items.removeItem = removeItem
items.editItem = editItem

return items
