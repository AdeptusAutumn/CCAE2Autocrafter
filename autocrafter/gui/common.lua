--[[
    AE2 Auto Stock Crafter v3.4
    Module: autocrafter.gui.common

    Terminal setup, shared drawing helpers, the pager used by every scrolling
    screen, and the shared S/C search prompt.

    This is the only GUI module other GUI modules may require (V3_SPEC.md §3).

    Target: Lua 5.1 (CC:Tweaked 1.20.1)
]]

local configModule = require("autocrafter.config")
local util = require("autocrafter.util")

local formatNumber = util.formatNumber

------------------------------------------------------------
-- TERMINAL SIZE / PAGE SIZES
------------------------------------------------------------

-- Live terminal size. `clear()` refreshes these, which is what keeps paging and
-- monitor layout correct after the computer is resized mid-session.
local w, h = term.getSize()

local MENU_ITEMS_PER_PAGE = math.max(5, h - 10)
local TERM_MONITOR_ITEMS_PER_PAGE = math.max(2, math.floor((h - 7) / 3))

local function getWidth()
    return w
end

local function getHeight()
    return h
end

local function getMenuPageSize()
    return MENU_ITEMS_PER_PAGE
end

local function getMonitorPageSize()
    return TERM_MONITOR_ITEMS_PER_PAGE
end

------------------------------------------------------------
-- BASIC DRAWING
------------------------------------------------------------

-- Drains queued char events left behind by a shortcut key press (v2 behaviour:
-- spin until a 0.05s timer fires, discarding everything in between).
local function flushCharEvents()
    local timer = os.startTimer(0.05)
    while true do
        local event, p1 = os.pullEvent()
        if event == "timer" and p1 == timer then
            break
        end
    end
end

local function clear()
    w, h = term.getSize()
    MENU_ITEMS_PER_PAGE = math.max(5, h - 10)
    TERM_MONITOR_ITEMS_PER_PAGE = math.max(2, math.floor((h - 7) / 3))
    term.clear()
    term.setCursorPos(1, 1)
end

local function header(title)
    clear()

    print("========================================")
    print("      AE2 AUTO STOCK CRAFTER v" .. configModule.VERSION)
    print("========================================")
    print(title or "")
    print("----------------------------------------")
end

local function pause(message)
    print()
    print(message or "Press any key to continue...")
    os.pullEvent("key")
    flushCharEvents()
end

------------------------------------------------------------
-- NUMBER INPUT
------------------------------------------------------------

local function askNumber(prompt, default)
    flushCharEvents()
    term.setCursorBlink(true)

    while true do
        term.write(prompt)

        if default ~= nil then
            term.write(" [" .. tostring(default) .. "]")
        end

        term.write(": ")

        local input = read()

        if input == "" and default ~= nil then
            term.setCursorBlink(false)
            return tonumber(default)
        end

        local number = tonumber(input)

        if number and number >= 0 and number == math.floor(number) then
            term.setCursorBlink(false)
            return number
        end

        print("Please enter a whole number (0 or higher).")
    end
end

------------------------------------------------------------
-- YES / NO PROMPT
------------------------------------------------------------

-- Arrow-key confirmation. Deliberately avoids letter keys: keys.y/keys.n are
-- physical US-layout keycodes, so on a German (or any QWERTZ) keyboard the key
-- labelled Y reports the keycode for Z and a "press Y" prompt is unusable
-- there. Arrow keys are in the same position on every layout.
--
-- Returns true for Yes, false for No. Enter accepts the highlighted choice.
local function askConfirm(question, defaultYes)
    local choice = defaultYes and 1 or 2
    local labels = { "Yes", "No" }

    flushCharEvents()

    while true do
        term.write(question .. " ")

        for i, label in ipairs(labels) do
            if i == choice then
                term.write("[" .. label .. "]")
            else
                term.write(" " .. label .. " ")
            end

            if i < #labels then
                term.write("  ")
            end
        end

        local event, p1 = os.pullEvent()

        if event == "key" then
            if p1 == keys.left then
                choice = math.max(1, choice - 1)
            elseif p1 == keys.right then
                choice = math.min(#labels, choice + 1)
            elseif p1 == keys.enter then
                print()
                return choice == 1
            elseif p1 == keys.q or p1 == keys.escape then
                print()
                return false
            end
        end

        -- Redraw over the prompt line.
        local _, y = term.getCursorPos()
        term.setCursorPos(1, y)
        term.clearLine()
    end
end

------------------------------------------------------------
-- PAGER
------------------------------------------------------------

-- V3_SPEC.md §6.1: every scrolling screen goes through this.
--
-- Pagination is a per-screen {selected, offset} pair plus a pageSize. This module
-- owns the clamping rules so add/remove/edit/runMonitor cannot drift apart.

-- Returns -1 / 1 when the key is a page-step key (Left/Right, V3_SPEC.md §5.2),
-- otherwise nil.
local function pageDelta(key)
    if key == keys.left then
        return -1
    elseif key == keys.right then
        return 1
    end

    return nil
end

-- Clamps a selection/window pair against the current list length.
-- Returns selected, offset, maxOffset, visibleCount.
local function clampWindow(selected, offset, total, pageSize)
    pageSize = math.max(1, pageSize or MENU_ITEMS_PER_PAGE)

    if total <= 0 then
        return 1, 0, 0, 0
    end

    if selected > total then
        selected = total
    elseif selected < 1 then
        selected = 1
    end

    -- Keep the selected row inside the visible window.
    if selected <= offset then
        offset = selected - 1
    elseif selected > offset + pageSize then
        offset = selected - pageSize
    end

    local maxOffset = math.max(0, total - pageSize)

    if offset > maxOffset then
        offset = maxOffset
    elseif offset < 0 then
        offset = 0
    end

    local visibleCount = math.min(pageSize, total - offset)

    return selected, offset, maxOffset, visibleCount
end

-- Applies a Left/Right page step to a selection/window pair.
local function stepPage(selected, offset, total, pageSize, delta)
    pageSize = math.max(1, pageSize or MENU_ITEMS_PER_PAGE)

    local _, _, maxOffset = clampWindow(selected, offset, total, pageSize)

    if delta < 0 then
        selected = math.max(1, selected - pageSize)
        offset = math.max(0, offset - pageSize)
    else
        selected = math.min(total, selected + pageSize)
        offset = math.min(maxOffset, offset + pageSize)
    end

    return selected, offset
end

-- Page indicator text, e.g. (3, 5) -> "Page 3/5".
local function pageLabel(selected, total, pageSize)
    pageSize = math.max(1, pageSize or MENU_ITEMS_PER_PAGE)

    local currentPage = math.floor((math.max(1, selected) - 1) / pageSize) + 1
    local totalPages = math.max(1, math.ceil(total / pageSize))

    return currentPage, totalPages
end

------------------------------------------------------------
-- SEARCH FILTER
------------------------------------------------------------

-- V3_SPEC.md §4.5. Case-insensitive plain substring match against the display
-- name and the registry name. An empty query matches everything.
local function matchesSearch(entry, query)
    if query == nil or query == "" then
        return true
    end

    local needle = tostring(query):lower()

    local name = tostring(entry.displayName or ""):lower()
    if name:find(needle, 1, true) then
        return true
    end

    local registry = tostring(entry.name or ""):lower()

    return registry:find(needle, 1, true) ~= nil
end

-- Filters a list in place-agnostic fashion (does not mutate the input).
local function filterList(list, query)
    if query == nil or query == "" then
        return list
    end

    local filtered = {}

    for _, entry in ipairs(list) do
        if matchesSearch(entry, query) then
            table.insert(filtered, entry)
        end
    end

    return filtered
end

-- Shared "S" modal used by both addItem and removeItem. Returns the new query
-- string (empty means "show all").
local function promptSearch(heading, current)
    header(heading or "SEARCH CRAFTABLE ITEMS")

    if current and current ~= "" then
        print("Current search: " .. current)
    end

    print("Leave empty to show all items.")
    print()
    term.write("Search: ")
    term.setCursorBlink(true)
    local input = read()
    term.setCursorBlink(false)

    return input or ""
end

-- Header line describing the active filter, e.g. "Search: 'iron'  |  Found: 12".
local function searchStatusLine(query, found)
    local filterInfo = (query ~= "") and ("'" .. util.truncate(query, 18) .. "'") or "(all)"

    return "Search: " .. filterInfo .. "  |  Found: " .. found
end

return {
    -- terminal geometry
    getWidth = getWidth,
    getHeight = getHeight,
    getMenuPageSize = getMenuPageSize,
    getMonitorPageSize = getMonitorPageSize,
    -- drawing / input
    clear = clear,
    header = header,
    pause = pause,
    flushCharEvents = flushCharEvents,
    askNumber = askNumber,
    askConfirm = askConfirm,
    -- pager
    pageDelta = pageDelta,
    clampWindow = clampWindow,
    stepPage = stepPage,
    pageLabel = pageLabel,
    -- search
    matchesSearch = matchesSearch,
    filterList = filterList,
    promptSearch = promptSearch,
    searchStatusLine = searchStatusLine,
    -- pure helpers (re-export)
    formatNumber = formatNumber,
    truncate = util.truncate,
    padRight = util.padRight,
    getItemMin = util.getItemMin,
    getItemMax = util.getItemMax
}
