--[[
    AE2 Auto Stock Crafter v3.4
    For CC:Tweaked + Advanced Peripherals 0.7 or 0.8
    Minecraft 1.20.1 / 1.21.1

    Entry point: terminal setup, ME Bridge check, splash, then the main menu.
    Started either directly (`autocraftermain`) or via the installer.

    Requires:
        - ComputerCraft / CC:Tweaked
        - Advanced Peripherals 0.7 or 0.8
        - AE2
        - Advanced Peripherals ME Bridge
        - An ME Bridge peripheral connected to the AE2 network

    Controls:
        Main menu / lists   Up/Down select, Enter confirm, Q/Esc back
        Paging              Left/Right arrow (all lists and the live monitor)
        Live monitor        Up/Down scroll, Left/Right page, R refresh, Q menu
        Add/Remove lists    S search, C clear search
        Edit list           T toggle enabled
        External monitor    Click Slideshow / < / > on colour (Advanced) monitors
        Monitor text size   Settings -> Monitor Scale (Left/Right, 0.5x - 5.0x)

    Configuration is saved to:
        autocrafter.cfg

    Disclaimer: This program was primarily written by AI.

    Changelog: see /CHANGELOG.md
]]

local configModule = require("autocrafter.config")
local bridgeModule = require("autocrafter.bridge")
local peripheralModule = require("autocrafter.peripheral")
local updateModule = require("autocrafter.update")
local ui = require("autocrafter.gui.common")
local menuGui = require("autocrafter.gui.menu")

local config = configModule.config

term.setCursorBlink(false)

local clear = ui.clear

-- The ME Bridge is mandatory. findBridge() draws the fatal screen itself.
if not bridgeModule.findBridge() then
    return
end

-- Resolve the external monitor once; it is re-detected lazily later if unplugged.
peripheralModule.initMonitor()

-- Ask the published version.txt whether a newer release exists. This is
-- best-effort by design: bounded to a few seconds, silent on every failure, and
-- skipped entirely when the user turned it off. It must never gate crafting, so
-- the result is used only to display a notice.
--
-- Done before the first draw so the monitor shows the indicator immediately
-- rather than flipping to it after a redraw.
local updateAvailable, latestVersion = updateModule.check()

local args = { ... }

clear()

print("AE2 Auto Stock Crafter v" .. configModule.VERSION)
print()
print("ME Bridge detected (AP " .. bridgeModule.getApiVersion() .. " API).")
print("Configured items: " .. #config.items)

if updateAvailable then
    print()
    print("Update available: v" .. tostring(latestVersion)
        .. " (running v" .. configModule.VERSION .. ")")
    print("Run the installer to update.")
end

-- Auto-start monitoring if launched from the startup script ("monitor" arg) or if
-- the startup toggle is set and items are configured.
if args[1] == "monitor" or (config.startupEnabled and #config.items > 0) then
    print()
    print("Auto-starting live monitor...")
    sleep(0.5)
    menuGui.runMonitor()
end

menuGui.mainMenu()
