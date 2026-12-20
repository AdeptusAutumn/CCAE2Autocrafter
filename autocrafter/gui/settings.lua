--[[
    AE2 Auto Stock Crafter v3.4
    Module: autocrafter.gui.settings

    Settings menu and the startup-script installer.

    Target: Lua 5.1 (CC:Tweaked 1.20.1)
]]

local configModule = require("autocrafter.config")
local peripheralModule = require("autocrafter.peripheral")
local util = require("autocrafter.util")
local ui = require("autocrafter.gui.common")

local config = configModule.config
local saveConfig = configModule.saveConfig

local header = ui.header
local pause = ui.pause
local flushCharEvents = ui.flushCharEvents

local settings = {}

------------------------------------------------------------
-- STARTUP SCRIPT
------------------------------------------------------------

-- Writes /startup.lua pointing at whatever program is currently running, so the
-- generated line stays correct as the entry point is renamed. V3_SPEC.md §8.1.
local function updateStartupScript(enable)
    if enable then
        local programPath = shell.getRunningProgram()
        local file = fs.open(configModule.STARTUP_FILE, "w")
        if not file then
            return false, "Could not open /" .. configModule.STARTUP_FILE .. " for writing."
        end
        file.write("-- AE2 Auto Stock Crafter v" .. configModule.VERSION .. " Startup\n")
        file.write(string.format("shell.run(%q, \"monitor\")\n", "/" .. programPath))
        file.close()
        config.startupEnabled = true
        saveConfig()
        return true
    else
        if fs.exists(configModule.STARTUP_FILE) then
            fs.delete(configModule.STARTUP_FILE)
        end
        config.startupEnabled = false
        saveConfig()
        return true
    end
end

------------------------------------------------------------
-- MENU
------------------------------------------------------------

local function settingsMenu()
    local selected = 1

    while true do
        header("SETTINGS")

        local monStatus = config.useMonitor and "ENABLED" or "DISABLED"
        local monDevice = config.monitorName or "None"
        local startupStatus = config.startupEnabled and "ENABLED" or "DISABLED"
        local scaleValue = configModule.normalizeMonitorScale(config.monitorScale)
        local slideshowStatus = config.slideshowEnabled and "ON" or "OFF"
        local updateStatus = config.checkForUpdates and "ON" or "OFF"

        local options = {
            "External Monitor: " .. monStatus,
            "Detect / Select Monitor (" .. monDevice .. ")",
            "Monitor Scale: " .. tostring(scaleValue) .. "x",
            "Slideshow: " .. slideshowStatus,
            "Check for Updates: " .. updateStatus,
            "Run on Startup: " .. startupStatus,
            "Back to Main Menu"
        }

        for i, option in ipairs(options) do
            if i == selected then
                print("> " .. option)
            else
                print("  " .. option)
            end
        end

        print()
        print("----------------------------------------")
        if config.useMonitor then
            if peripheralModule.getMonitor() then
                print("Connected monitor: " .. tostring(config.monitorName))
            else
                print("Monitor enabled, but no monitor found.")
            end
        end

        if selected == 3 then
            print("Left/Right: change scale (0.5 - 5.0)")
        elseif selected == 4 then
            print("Enter: toggle slideshow (colour monitors)")
        elseif selected == 5 then
            print("Enter: toggle the startup update check")
        end
        print("Up/Down: Select  |  Enter: Toggle  |  Q: Back")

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

        elseif (key == keys.left or key == keys.right) and selected == 3 then
            -- Monitor Scale. Only legal values are ever stored (V3_SPEC.md §5.3).
            local direction = (key == keys.left) and -1 or 1
            config.monitorScale = configModule.cycleMonitorScale(config.monitorScale, direction)
            saveConfig()

            local applied = peripheralModule.applyMonitorScale()

            header("MONITOR SCALE")
            print("Text scale set to " .. tostring(config.monitorScale) .. "x")

            if not config.useMonitor then
                print()
                print("External monitor is disabled.")
                print("The scale will be applied when one")
                print("is enabled.")
            elseif not applied then
                print()
                print("No monitor attached; applying later.")
            end
            pause()

        elseif key == keys.enter then
            flushCharEvents()

            if selected == 1 then
                config.useMonitor = not config.useMonitor
                saveConfig()
                peripheralModule.initMonitor()

                header("EXTERNAL MONITOR")
                if config.useMonitor then
                    print("External monitor support ENABLED.")
                    print()
                    if peripheralModule.getMonitor() then
                        print("Connected to: " .. tostring(config.monitorName))
                    else
                        print("No monitor currently attached.")
                        print("Attach a monitor and it will be")
                        print("detected automatically.")
                    end
                else
                    print("External monitor support DISABLED.")
                end
                pause()

            elseif selected == 2 then
                header("DETECT MONITOR")
                local found = peripheral.find("monitor")
                if found then
                    config.monitorName = peripheral.getName(found)
                    config.useMonitor = true
                    saveConfig()
                    peripheralModule.initMonitor()
                    print("Monitor detected and enabled:")
                    print("  " .. tostring(config.monitorName))
                else
                    peripheralModule.setMonitor(nil)
                    print("No ComputerCraft monitor found.")
                    print("Make sure a monitor is attached")
                    print("directly or via wired modem.")
                end
                pause()

            elseif selected == 3 then
                -- Enter advances the scale as a convenience alongside Left/Right.
                config.monitorScale = configModule.cycleMonitorScale(config.monitorScale, 1)
                saveConfig()
                peripheralModule.applyMonitorScale()
                -- No pause: let the user see the value tick over.

            elseif selected == 4 then
                config.slideshowEnabled = not config.slideshowEnabled
                saveConfig()
                -- Monitor redraws on the next refresh cycle.

            elseif selected == 5 then
                config.checkForUpdates = not config.checkForUpdates
                saveConfig()
                -- Takes effect on the next start; no need to re-check now.

            elseif selected == 6 then
                local targetState = not config.startupEnabled
                local ok, err = updateStartupScript(targetState)

                header("RUN ON STARTUP")
                if not ok then
                    print("ERROR: " .. tostring(err))
                elseif config.startupEnabled then
                    print("Startup script INSTALLED (/startup.lua).")
                    print()
                    print("The autocrafter will automatically")
                    print("start monitoring when the computer")
                    print("boots up.")
                else
                    print("Startup script REMOVED.")
                    print()
                    print("The program will no longer start")
                    print("automatically on boot.")
                end
                pause()

            elseif selected == 7 then
                return
            end

        elseif key == keys.q or key == keys.escape then
            flushCharEvents()
            return
        end
    end
end

settings.updateStartupScript = updateStartupScript
settings.settingsMenu = settingsMenu

return settings