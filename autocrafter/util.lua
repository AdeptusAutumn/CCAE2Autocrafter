--[[
    AE2 Auto Stock Crafter v3.1
    Module: autocrafter.util

    Pure, side-effect-free helpers shared by every layer. This module exists so
    the core (bridge/logic) and the GUI can use the same helpers without the core
    ever having to reach into gui/ — which would violate V3_SPEC.md §3's one-way
    dependency rule.

    Only depends on Lua builtins. No CC peripherals, no config, no I/O.

    Target: Lua 5.1 (CC:Tweaked 1.20.1)
]]

local util = {}

-- pcall wrapper that also handles multi-return peripheral calls.
function util.safeCall(func, ...)
    local args = { ... }

    local ok, a, b, c, d = pcall(function()
        return func(unpack(args))
    end)

    if not ok then
        return false, a
    end

    return true, a, b, c, d
end

-- 1234567 -> "1,234,567"
function util.formatNumber(n)
    n = tonumber(n) or 0

    local str = tostring(math.floor(n))

    while true do
        local newStr, count = str:gsub("^(-?%d+)(%d%d%d)", "%1,%2")

        str = newStr

        if count == 0 then
            break
        end
    end

    return str
end

-- Shortens to `length` characters, reserving 3 for the ellipsis.
function util.truncate(text, length)
    text = tostring(text or "")

    if length <= 0 then
        return ""
    end

    if #text <= length then
        return text
    end

    if length <= 3 then
        return text:sub(1, length)
    end

    return text:sub(1, length - 3) .. "..."
end

-- Pads (or clips) to exactly `length` characters.
function util.padRight(text, length)
    text = tostring(text or "")
    if #text >= length then
        return text:sub(1, length)
    end
    return text .. string.rep(" ", length - #text)
end

-- Threshold accessors. Legacy v1 configs stored a single `threshold`.
function util.getItemMin(item)
    return tonumber(item.minThreshold or item.threshold) or 0
end

function util.getItemMax(item)
    local minVal = util.getItemMin(item)
    local maxVal = tonumber(item.maxThreshold or item.threshold) or minVal
    if maxVal < minVal then
        maxVal = minVal
    end
    return maxVal
end

return util
