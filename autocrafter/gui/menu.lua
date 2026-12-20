--[[
    AE2 Auto Stock Crafter v3.4
    Module: autocrafter.gui.menu

    The main menu and the live-monitor event loop. This is the only long-lived
    loop in the program.

    Target: Lua 5.1 (CC:Tweaked 1.20.1)
]]

local configModule = require("autocrafter.config")
local peripheralModule = require("autocrafter.peripheral")
local logic = require("autocrafter.logic")
local util = require("autocrafter.util")
local ui = require("autocrafter.gui.common")
local monitorGui = require("autocrafter.gui.monitor")
local itemsGui = require("autocrafter.gui.items")
local settingsGui = require("autocrafter.gui.settings")

local config = configModule.config
local saveConfig = configModule.saveConfig

local header = ui.header
local clear = ui.clear
local flushCharEvents = ui.flushCharEvents
local pageDelta = ui.pageDelta
local getMonitorPageSize = ui.getMonitorPageSize

local menu = {}

------------------------------------------------------------
-- LIVE MONITOR
------------------------------------------------------------

local function runMonitor()
    local monitorOffset = 0
    local extPage = 1

    while true do
        -- logic keeps the in-flight request bookkeeping itself, so re-entering
        -- the monitor does not forget crafts that are already running.
        local statuses = logic.pollAllItems()
        local sortedIndices = logic.getSortedMonitorIndices(statuses)
        local maxOffset, monitorInfo =
            monitorGui.drawMonitorDisplay(statuses, sortedIndices, monitorOffset, extPage)

        local totalPagesExt = monitorInfo and monitorInfo.totalPages or 1
        local monW = monitorInfo and monitorInfo.mw
        local monH = monitorInfo and monitorInfo.mh

        local timer = os.startTimer(configModule.CHECK_INTERVAL)

        while true do
            local event, p1, p2, p3 = os.pullEvent()

            if event == "key" then
                local delta = pageDelta(p1)

                if p1 == keys.q or p1 == keys.escape then
                    flushCharEvents()
                    return
                elseif p1 == keys.r then
                    flushCharEvents()
                    break
                elseif p1 == keys.up then
                    if monitorOffset > 0 then
                        monitorOffset = monitorOffset - 1
                        maxOffset, monitorInfo = monitorGui.drawMonitorDisplay(
                            statuses, sortedIndices, monitorOffset, extPage)
                        totalPagesExt = monitorInfo and monitorInfo.totalPages or 1
                    end
                elseif p1 == keys.down then
                    if monitorOffset < maxOffset then
                        monitorOffset = monitorOffset + 1
                        maxOffset, monitorInfo = monitorGui.drawMonitorDisplay(
                            statuses, sortedIndices, monitorOffset, extPage)
                        totalPagesExt = monitorInfo and monitorInfo.totalPages or 1
                    end
                elseif delta then
                    -- Left/Right replaces PgUp/PgDn (V3_SPEC.md §5.2)
                    local pageSize = getMonitorPageSize()

                    if delta < 0 then
                        monitorOffset = math.max(0, monitorOffset - pageSize)
                    else
                        monitorOffset = math.min(maxOffset, monitorOffset + pageSize)
                    end

                    maxOffset, monitorInfo = monitorGui.drawMonitorDisplay(
                        statuses, sortedIndices, monitorOffset, extPage)
                    totalPagesExt = monitorInfo and monitorInfo.totalPages or 1
                end

            elseif event == "monitor_touch" then
                -- p1 = side/network name, p2/p3 = x/y in character cells.
                local touchSide = p1
                local tx, ty = p2, p3

                -- Only the selected external monitor, and only while it is enabled
                -- (V3_SPEC.md §8.4).
                local selectedName = config.monitorName

                if config.useMonitor
                    and peripheralModule.getMonitor()
                    and selectedName ~= nil
                    and touchSide == selectedName
                    and monW and monH
                then
                    local action = monitorGui.hitTestSlideButton(monW, monH, tx, ty)

                    if action == "prev" then
                        -- Stepping also stops the slideshow so the user keeps control.
                        extPage = math.max(1, extPage - 1)
                        config.slideshowEnabled = false
                        saveConfig()
                    elseif action == "next" then
                        extPage = math.min(math.max(1, totalPagesExt), extPage + 1)
                        config.slideshowEnabled = false
                        saveConfig()
                    elseif action == "toggle" then
                        config.slideshowEnabled = not config.slideshowEnabled
                        saveConfig()
                    end

                    if action then
                        maxOffset, monitorInfo = monitorGui.drawMonitorDisplay(
                            statuses, sortedIndices, monitorOffset, extPage)
                        totalPagesExt = monitorInfo and monitorInfo.totalPages or 1
                    end
                end

            elseif event == "monitor_resize" then
                -- Re-derive the layout; the next draw call handles the new size.
                if config.useMonitor and p1 == config.monitorName then
                    peripheralModule.applyMonitorScale()
                end

                maxOffset, monitorInfo = monitorGui.drawMonitorDisplay(
                    statuses, sortedIndices, monitorOffset, extPage)
                totalPagesExt = monitorInfo and monitorInfo.totalPages or 1

            elseif event == "timer" and p1 == timer then
                -- Advance the external monitor page on each refresh cycle, but
                -- only while the slideshow is enabled (V3_SPEC.md §5.4).
                if config.slideshowEnabled and totalPagesExt and totalPagesExt > 1 then
                    extPage = (extPage % totalPagesExt) + 1
                elseif totalPagesExt and totalPagesExt > 0 then
                    if extPage > totalPagesExt then
                        extPage = 1
                    end
                else
                    extPage = 1
                end
                break
            end
        end
    end
end

------------------------------------------------------------
-- MAIN MENU
------------------------------------------------------------

local function mainMenu()
    local selected = 1

    while true do
        header("MAIN MENU")

        local options = {
            "Start monitoring",
            "Add craftable item",
            "Edit configured items",
            "Remove configured item",
            "Settings",
            "Exit"
        }

        for i, option in ipairs(options) do
            if i == selected then
                print("> " .. option)
            else
                print("  " .. option)
            end
        end

        print()
        print("Configured items: " .. #config.items)

        local monHandle = peripheralModule.getMonitor()
        print("External monitor: " ..
            (config.useMonitor and (monHandle and config.monitorName or "Searching...") or "OFF"))
        print("Run at startup:   " .. (config.startupEnabled and "ON" or "OFF"))

        local _, key = os.pullEvent("key")

        if key == keys.up then
            selected = selected - 1
            if selected < 1 then
                selected = #options
            end

        elseif key == keys.down then
            selected = selected + 1
            if selected > #options then
                selected = 1
            end

        elseif key == keys.enter then
            flushCharEvents()

            if selected == 1 then
                runMonitor()

            elseif selected == 2 then
                itemsGui.addItem()

            elseif selected == 3 then
                itemsGui.editItem()

            elseif selected == 4 then
                itemsGui.removeItem()

            elseif selected == 5 then
                settingsGui.settingsMenu()

            elseif selected == 6 then
                clear()
                print("Goodbye.")
                return
            end

        elseif key == keys.q then
            flushCharEvents()
            clear()
            return
        end
    end
end

menu.runMonitor = runMonitor
menu.mainMenu = mainMenu

return menu