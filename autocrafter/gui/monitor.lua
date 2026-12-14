--[[
    AE2 Auto Stock Crafter v3.1
    Module: autocrafter.gui.monitor

    External-monitor rendering plus the terminal live display, and the touch
    control bar for Advanced (colour) monitors.

    Per V3_SPEC.md §5.4 / §6.2 the geometry that draws the slide buttons is the
    same geometry that hit-tests them: monitorLayout() is the single source of
    truth, and slideButtons() is derived from it.

    Target: Lua 5.1 (CC:Tweaked 1.20.1)
]]

local configModule = require("autocrafter.config")
local peripheralModule = require("autocrafter.peripheral")
local logic = require("autocrafter.logic")
local updateModule = require("autocrafter.update")
local util = require("autocrafter.util")
local ui = require("autocrafter.gui.common")

local config = configModule.config

local formatNumber = util.formatNumber
local truncate = util.truncate
local padRight = util.padRight
local getItemMin = util.getItemMin
local getItemMax = util.getItemMax

local header = ui.header
local getWidth = ui.getWidth

local getItemStateLabel = logic.getItemStateLabel

local monitor = {}

------------------------------------------------------------
-- LAYOUT (single source of truth)
------------------------------------------------------------

-- The three slide-button labels. Order is the draw order.
local SLIDE_PREV = "<"
local SLIDE_NEXT = ">"
local SLIDE_LABEL_ON = " Slideshow "
local SLIDE_LABEL_OFF = " Slideshow "  -- same width on purpose; colour conveys state

-- Computes everything both the renderer and the hit-tester need.
--
-- Returns a table:
--   mw, mh            monitor size
--   linesPerItem      1 (compact, wide) or 2 (tall)
--   headerLines       2
--   footerLines       1
--   itemsPerPage      rows available for items
--   totalPages        for `itemCount` items
--   itemY             first row index used by items (always 3)
--   touchCapable      true on colour (Advanced) monitors
--   buttons           {} of {label, x, y, w, action} in character cells, or {}
--                     when the footer cannot fit them
local function monitorLayout(mw, mh, itemCount, opts)
    opts = opts or {}
    itemCount = math.max(0, itemCount or 0)

    local linesPerItem = (mw >= 38) and 1 or 2
    local headerLines = 2
    local footerLines = 1
    local availLines = math.max(linesPerItem, mh - headerLines - footerLines)
    local itemsPerPage = math.max(1, math.floor(availLines / linesPerItem))
    local totalPages = math.max(1, math.ceil(itemCount / itemsPerPage))
    local itemY = 3

    local layout = {
        mw = mw,
        mh = mh,
        linesPerItem = linesPerItem,
        headerLines = headerLines,
        footerLines = footerLines,
        availLines = availLines,
        itemsPerPage = itemsPerPage,
        totalPages = totalPages,
        itemY = itemY,
        touchCapable = opts.touchCapable == true,
        buttons = {}
    }

    if not layout.touchCapable then
        return layout
    end

    -- Build the footer control bar. Minimum viable element is the Slideshow
    -- label (V3_SPEC.md §6.2): if it does not fit, fall back to the plain page
    -- indicator and no buttons, i.e. v2 behaviour.
    local label = config.slideshowEnabled and SLIDE_LABEL_ON or SLIDE_LABEL_OFF
    local labelW = #label
    local buttonW = 3  -- "<" with one space either side

    if labelW > mw then
        return layout
    end

    -- Draw order left to right, matching the spec's ` Slideshow | < | > `.
    -- Progressively drop the least important element if the line is too narrow:
    -- first the next-page button, then the previous-page button.
    local order = {
        { label = label, action = "toggle", w = labelW },
        { label = SLIDE_PREV, action = "prev", w = buttonW },
        { label = SLIDE_NEXT, action = "next", w = buttonW }
    }

    local build = function(count)
        local buttons = {}
        local x = 1

        for i = 1, count do
            local spec = order[i]
            buttons[#buttons + 1] = {
                label = spec.label,
                x = x,
                y = mh,
                w = spec.w,
                action = spec.action
            }
            x = x + spec.w + 1  -- one blank cell between controls
        end

        return buttons
    end

    local total = 1
    for _, spec in ipairs(order) do
        total = total + spec.w + 1
    end

    -- Try all three, then label + prev, then label alone.
    for count = 3, 1, -1 do
        local buttons = build(count)
        local last = buttons[#buttons]
        local used = last.x + last.w - 1

        if used <= mw then
            layout.buttons = buttons
            layout.footerUsed = used
            return layout
        end
    end

    return layout
end

-- Public: hit-test geometry. Derived from monitorLayout so the drawn bar and the
-- clickable bar cannot disagree.
local function slideButtons(mw, mh)
    -- itemCount is irrelevant to the button bar, but totalPages/paging feel wrong
    -- with 0; pass the live item count for a faithful layout.
    local itemCount = 0

    if config and type(config.items) == "table" then
        itemCount = #config.items
    end

    local layout = monitorLayout(mw, mh, math.max(itemCount, 1), {
        touchCapable = peripheralModule.isTouchCapable()
    })

    return layout.buttons
end

-- Resolves a monitor-relative cell to a button action, or nil.
local function hitTestSlideButton(mw, mh, x, y)
    for _, button in ipairs(slideButtons(mw, mh)) do
        if y == button.y and x >= button.x and x < (button.x + button.w) then
            return button.action
        end
    end

    return nil
end

------------------------------------------------------------
-- EXTERNAL MONITOR RENDER
------------------------------------------------------------

-- Returns { totalPages = n, mw = mw, mh = mh }. Callers only rely on totalPages.
local function drawExternalMonitor(statuses, sortedIndices, extPage)
    if not config.useMonitor then
        return { totalPages = 1 }
    end

    -- Re-detect monitor if needed
    local extMonitor = peripheralModule.getMonitor()

    if not extMonitor or not peripheral.isPresent(config.monitorName or "") then
        extMonitor = peripheralModule.findExternalMonitor()
        peripheralModule.setMonitor(extMonitor)

        if extMonitor then
            pcall(extMonitor.setTextScale, configModule.normalizeMonitorScale(config.monitorScale))
        end
    end

    if not extMonitor then
        return { totalPages = 1 }
    end

    local okSize, mw, mh = pcall(extMonitor.getSize)
    if not okSize or not mw or not mh then
        peripheralModule.setMonitor(nil)
        return { totalPages = 1 }
    end

    local okColor, isColor = pcall(extMonitor.isColor)
    isColor = okColor and isColor == true

    local function setFg(col)
        if isColor and col then
            pcall(extMonitor.setTextColor, col)
        end
    end

    pcall(extMonitor.setBackgroundColor, colors.black)
    setFg(colors.white)
    pcall(extMonitor.clear)

    -- Header
    local title = "AE2 AUTOCRAFTER"

    setFg(colors.yellow)
    pcall(extMonitor.setCursorPos, 1, 1)
    pcall(extMonitor.write, truncate(title, mw))

    -- Update notice, right-aligned on the title line. Only appears when a
    -- strictly newer version was fetched successfully at startup. Degrades to a
    -- shorter form, then disappears, rather than stealing space from the title.
    -- Mono monitors still get the text; setFg just ignores the colour there.
    if updateModule.isUpdateAvailable() then
        local notice = nil

        for _, candidate in ipairs({ "Update available!", "Update!", "!" }) do
            if mw >= #title + 1 + #candidate then
                notice = candidate
                break
            end
        end

        if notice then
            pcall(extMonitor.setCursorPos, mw - #notice + 1, 1)
            pcall(extMonitor.write, notice)
        end
    end

    local layout = monitorLayout(mw, mh, #sortedIndices, { touchCapable = isColor })

    if #sortedIndices == 0 then
        setFg(colors.lightGray)
        pcall(extMonitor.setCursorPos, 1, 3)
        pcall(extMonitor.write, truncate("No active items configured.", mw))
        setFg(colors.white)
        return { totalPages = 1, mw = mw, mh = mh, layout = layout }
    end

    local linesPerItem = layout.linesPerItem
    local footerLines = layout.footerLines
    local itemsPerPage = layout.itemsPerPage
    local totalPages = layout.totalPages

    if extPage > totalPages then
        extPage = 1
    elseif extPage < 1 then
        extPage = 1
    end

    -- Count active crafts and issues for summary bar
    local craftingCount = 0
    local issueCount = 0
    for _, idx in ipairs(sortedIndices) do
        local st = statuses[idx]
        if st then
            if st.crafting or st.justStarted then
                craftingCount = craftingCount + 1
            elseif st.error or not st.craftable then
                issueCount = issueCount + 1
            end
        end
    end

    setFg(colors.lightGray)
    pcall(extMonitor.setCursorPos, 1, 2)
    local summary = string.format("Craft:%d Err:%d Tot:%d", craftingCount, issueCount, #sortedIndices)
    pcall(extMonitor.write, truncate(summary, mw))

    local startIdx = (extPage - 1) * itemsPerPage + 1
    local endIdx = math.min(#sortedIndices, startIdx + itemsPerPage - 1)

    local y = layout.itemY
    for i = startIdx, endIdx do
        local idx = sortedIndices[i]
        local item = config.items[idx]
        local status = statuses[idx]

        if item and status and y <= (mh - footerLines) then
            local stateLabel, stateColor = getItemStateLabel(status, item)
            local minT = formatNumber(getItemMin(item))
            local maxT = formatNumber(getItemMax(item))
            local amt = formatNumber(status.amount)
            local stockStr = amt .. "/" .. minT .. "-" .. maxT

            if linesPerItem == 1 then
                local stateField = "[" .. stateLabel .. "]"
                local nameWidth = math.max(6, mw - #stockStr - #stateField - 2)
                local nameStr = padRight(truncate(item.displayName or item.name, nameWidth), nameWidth)

                pcall(extMonitor.setCursorPos, 1, y)
                setFg(colors.white)
                pcall(extMonitor.write, nameStr .. " ")
                setFg(colors.lightGray)
                pcall(extMonitor.write, stockStr .. " ")
                setFg(stateColor)
                pcall(extMonitor.write, stateField)
                y = y + 1
            else
                pcall(extMonitor.setCursorPos, 1, y)
                setFg(colors.white)
                pcall(extMonitor.write, truncate(item.displayName or item.name, mw))

                if y + 1 <= (mh - footerLines) then
                    pcall(extMonitor.setCursorPos, 1, y + 1)
                    setFg(colors.lightGray)
                    pcall(extMonitor.write, truncate(stockStr .. " ", mw))
                    local curX = math.min(mw, #stockStr + 2)
                    pcall(extMonitor.setCursorPos, curX, y + 1)
                    setFg(stateColor)
                    pcall(extMonitor.write, truncate("[" .. stateLabel .. "]", mw - curX + 1))
                end
                y = y + 2
            end
        end
    end

    -- Footer: control bar on touch-capable monitors, plain page indicator otherwise.
    pcall(extMonitor.setCursorPos, 1, mh)

    if #layout.buttons > 0 then
        -- Clear the footer line first so stale characters never show through.
        setFg(colors.gray)
        pcall(extMonitor.write, string.rep(" ", mw))

        for _, button in ipairs(layout.buttons) do
            if button.action == "toggle" then
                setFg(config.slideshowEnabled and colors.green or colors.red)
            else
                setFg(colors.lightGray)
            end

            pcall(extMonitor.setCursorPos, button.x, button.y)
            pcall(extMonitor.write, button.label)
        end
    else
        setFg(colors.gray)
        pcall(extMonitor.write, truncate(string.format("Page %d/%d", extPage, totalPages), mw))
    end

    setFg(colors.white)

    return { totalPages = totalPages, mw = mw, mh = mh, layout = layout }
end

------------------------------------------------------------
-- TERMINAL LIVE DISPLAY
------------------------------------------------------------

-- Returns (maxOffset, monitorInfo).
local function drawMonitorDisplay(statuses, sortedIndices, offset, extPage)
    header("LIVE MONITOR")

    local monitorInfo = drawExternalMonitor(statuses, sortedIndices, extPage)
    local totalPagesExt = monitorInfo.totalPages

    if #config.items == 0 then
        print()
        print("No items configured.")
        print()
        print("Press Q to return to menu.")
        return 0, { totalPages = totalPagesExt, mw = monitorInfo.mw, mh = monitorInfo.mh }
    end

    if #sortedIndices == 0 then
        print()
        print("All configured items are disabled.")
        print()
        print("Press Q to return to menu.")
        return 0, { totalPages = totalPagesExt, mw = monitorInfo.mw, mh = monitorInfo.mh }
    end

    local w = getWidth()
    -- The terminal display is a 3-line-per-item list (name / detail / blank), so
    -- its page size is not the shared MENU_ITEMS_PER_PAGE. Kept as in v2.
    local pageSize = ui.getMonitorPageSize()
    local maxOffset = math.max(0, #sortedIndices - pageSize)

    if offset > maxOffset then
        offset = maxOffset
    elseif offset < 0 then
        offset = 0
    end

    local visibleCount = math.min(pageSize, #sortedIndices - offset)

    for i = 1, visibleCount do
        local idx = sortedIndices[offset + i]
        local item = config.items[idx]
        local status = statuses[idx]

        if item and status then
            local stateLabel, stateColor = getItemStateLabel(status, item)
            local amount = formatNumber(status.amount)
            local minThresh = formatNumber(getItemMin(item))
            local maxThresh = formatNumber(getItemMax(item))
            local stockInfo = amount .. " (Min:" .. minThresh .. " Max:" .. maxThresh .. ")"

            -- Line 1: Item name + stock / thresholds
            local nameMax = math.max(10, w - #stockInfo - 1)
            print(padRight(truncate(item.displayName or item.name, nameMax), nameMax) .. " " .. stockInfo)

            -- Line 2: Status + Error message if any
            if term.isColor and term.isColor() and stateColor then
                term.setTextColor(stateColor)
            end

            local detail = "  [" .. stateLabel .. "]"
            if status.error then
                detail = detail .. " " .. status.error
            elseif status.justStarted and status.requested then
                detail = detail .. " (+" .. formatNumber(status.requested) .. ")"
            elseif status.crafting then
                detail = detail .. " In progress..."
            end
            print(truncate(detail, w))

            if term.isColor and term.isColor() then
                term.setTextColor(colors.white)
            end

            -- Blank separator line (3 lines per item)
            print()
        end
    end

    local currentPage = math.floor(offset / pageSize) + 1
    local totalPages = math.max(1, math.ceil(#sortedIndices / pageSize))

    print("----------------------------------------")
    print(string.format("Showing %d-%d of %d (Page %d/%d)",
        offset + 1, offset + visibleCount, #sortedIndices, currentPage, totalPages))
    term.write("Up/Dn/Lt/Rt: Scroll | R: Refresh | Q: Menu")

    return maxOffset, { totalPages = totalPagesExt, mw = monitorInfo.mw, mh = monitorInfo.mh }
end

monitor.monitorLayout = monitorLayout
monitor.slideButtons = slideButtons
monitor.hitTestSlideButton = hitTestSlideButton
monitor.drawExternalMonitor = drawExternalMonitor
monitor.drawMonitorDisplay = drawMonitorDisplay

return monitor
