--[[
    AE2 Auto Stock Crafter v3.3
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
local getMonitorPriority = logic.getMonitorPriority
local PRIORITY_OK = logic.PRIORITY_OK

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
--   availLines        rows available for content (items and the divider)
--   itemY             first row index used by items (always 3)
--   touchCapable      true on colour (Advanced) monitors
--   buttons           {} of {label, x, y, w, action} in character cells, or {}
--                     when the footer cannot fit them
--
-- Paging is deliberately *not* computed here: how many items fit depends on
-- whether the problem/stocked divider landed on the page, which is content, not
-- geometry. See paginateRows().
local function monitorLayout(mw, mh, opts)
    opts = opts or {}

    local linesPerItem = (mw >= 38) and 1 or 2
    local headerLines = 2
    local footerLines = 1
    local availLines = math.max(linesPerItem, mh - headerLines - footerLines)
    local itemY = 3

    local layout = {
        mw = mw,
        mh = mh,
        linesPerItem = linesPerItem,
        headerLines = headerLines,
        footerLines = footerLines,
        availLines = availLines,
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
    local layout = monitorLayout(mw, mh, {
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
-- ROW STREAM (divider plus pagination)
------------------------------------------------------------

-- Divider between "needs attention" and stocked items. Dashes rather than a
-- box-drawing character: CC's font has no box glyphs, and this reads as a rule
-- rather than as content on a monitor seen from across the base.
local DIVIDER_TEXT = "-"

-- Builds the ordered rows for one refresh: one row per item, plus a single
-- divider row in front of the first stocked item. The divider is only emitted
-- when both groups have members, so a monitor that is all problems (or all
-- healthy) shows no stray line.
--
-- Row shape: { index = n } or { divider = true }.
local function buildRows(sortedIndices, statuses)
    local boundary = nil

    -- sortedIndices is ordered by getMonitorPriority, so the first stocked item
    -- is the boundary. Using the same predicate as the sort is what keeps the
    -- divider attached to the group it labels.
    for i, idx in ipairs(sortedIndices) do
        local item = config.items[idx]
        local status = statuses[idx]

        if item and status and getMonitorPriority(status, item) == PRIORITY_OK then
            boundary = i
            break
        end
    end

    if boundary == nil or boundary <= 1 then
        boundary = nil
    end

    local rows = {}

    for i, idx in ipairs(sortedIndices) do
        if boundary and i == boundary then
            rows[#rows + 1] = { divider = true }
        end
        rows[#rows + 1] = { index = idx }
    end

    return rows
end

-- Packs rows into pages by text row rather than by item count. A 2-line item
-- costs two rows and the divider one, so a page holding the divider fits one
-- fewer item than a page that does not. Counting items instead would push the
-- last row of that page off the bottom of the monitor without warning.
--
-- Returns a list of pages, each a list of rows.
local function paginateRows(rows, linesPerItem, availLines)
    local pages = {}
    local current = {}
    local used = 0

    for _, row in ipairs(rows) do
        local height = row.divider and 1 or linesPerItem

        if used + height > availLines and #current > 0 then
            pages[#pages + 1] = current
            current = {}
            used = 0
        end

        -- A divider that would open a page marks nothing there: every item on
        -- that page is already stocked. Drop it rather than lead the page with
        -- a line belonging to the previous one.
        local opensPage = (#current == 0)

        if not (row.divider and opensPage) then
            current[#current + 1] = row
            used = used + height
        end
    end

    if #current > 0 or #pages == 0 then
        pages[#pages + 1] = current
    end

    return pages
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

    local layout = monitorLayout(mw, mh, { touchCapable = isColor })

    if #sortedIndices == 0 then
        setFg(colors.lightGray)
        pcall(extMonitor.setCursorPos, 1, 3)
        pcall(extMonitor.write, truncate("No active items configured.", mw))
        setFg(colors.white)
        return { totalPages = 1, mw = mw, mh = mh, layout = layout }
    end

    local linesPerItem = layout.linesPerItem
    local footerLines = layout.footerLines

    -- Rows (items plus the optional divider) are packed into pages by text row
    -- so the divider costs exactly one line of the monitor and never displaces
    -- an item without paging to it.
    local rows = buildRows(sortedIndices, statuses)
    local pages = paginateRows(rows, linesPerItem, layout.availLines)
    local totalPages = #pages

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

    -- Draws one item at row `y` and returns the next free row. Returns `y`
    -- unchanged when the row does not fit, matching the old clamp behaviour.
    local function drawItemRow(idx, y)
        local item = config.items[idx]
        local status = statuses[idx]

        if not item or not status or y > (mh - footerLines) then
            return y
        end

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
            return y + 1
        end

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

        return y + 2
    end

    local y = layout.itemY

    for _, row in ipairs(pages[extPage] or {}) do
        if row.divider then
            if y <= (mh - footerLines) then
                setFg(colors.gray)
                pcall(extMonitor.setCursorPos, 1, y)
                pcall(extMonitor.write, string.rep(DIVIDER_TEXT, mw))
                y = y + 1
            end
        else
            y = drawItemRow(row.index, y)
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
