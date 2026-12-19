--[[
    AE2 Auto Stock Crafter v3.3
    Module: autocrafter.update

    Version comparison and the once-per-boot "is a newer version published?"
    check.

    This module must never be able to break crafting. Every failure mode --
    HTTP disabled, no network, DNS failure, a 404, a truncated file, a
    malformed version string -- is treated as "no update known" and returns
    quietly. Nothing here throws, and nothing here blocks for long.

    Target: Lua 5.1 (CC:Tweaked 1.20.1)
]]

local configModule = require("autocrafter.config")

-- Result of the most recent successful check, or nil if none has succeeded.
-- Read by the monitor to draw the update indicator.
local latestVersion = nil

-- Parses "3.1" / "3.10.2" into a comparable tuple. Returns nil for anything
-- that is not purely dotted digits, so junk in version.txt is ignored rather
-- than being treated as newer.
local function parseVersion(text)
    if type(text) ~= "string" then
        return nil
    end

    -- Be forgiving about whitespace and a trailing newline, which is exactly
    -- what downloading a text file tends to produce.
    text = text:gsub("%s+", "")

    if text == "" then
        return nil
    end

    -- Reject malformed dotted forms that gmatch would silently skip over:
    -- "3..1" and "3." must not be read as "3.1" / "3".
    if text:sub(1, 1) == "." or text:sub(-1) == "."
        or text:find("..", 1, true) then
        return nil
    end

    local parts = {}

    for piece in text:gmatch("[^.]+") do
        local n = tonumber(piece)

        -- tonumber accepts "0x10", "1e3", " 1 " and "inf"; none of those are
        -- valid version components.
        if n == nil or n < 0 or n ~= math.floor(n) or not piece:match("^%d+$") then
            return nil
        end

        parts[#parts + 1] = n
    end

    if #parts == 0 then
        return nil
    end

    return parts
end

-- Compares two version tuples numerically, component by component.
-- Missing components are treated as 0, so 3.1 == 3.1.0.
-- Returns -1, 0 or 1, or nil if either side is unparseable.
local function compareParsed(a, b)
    if not a or not b then
        return nil
    end

    local count = math.max(#a, #b)

    for i = 1, count do
        local left = a[i] or 0
        local right = b[i] or 0

        if left < right then
            return -1
        elseif left > right then
            return 1
        end
    end

    return 0
end

-- Public: compares two version strings. Returns -1 if a < b, 0 if equal,
-- 1 if a > b, or nil if either cannot be parsed.
local function compareVersions(a, b)
    return compareParsed(parseVersion(a), parseVersion(b))
end

-- Public: true only when `candidate` is strictly newer than `current`.
-- An unparseable either side yields false, so a bad download never nags.
local function isNewer(candidate, current)
    local result = compareVersions(candidate, current)

    return result == 1
end

-- How long the update check may delay startup. http.get blocks for the whole
-- HTTP timeout when the network is unreachable, which on an auto-started
-- computer would stall the monitor appearing. Using http.request plus our own
-- timer keeps the worst case bounded.
local REQUEST_TIMEOUT = 3

-- Fetch a URL as text, waiting at most REQUEST_TIMEOUT seconds.
-- CC signals HTTP failure in several different ways (false, nil, a thrown
-- error, or an http_failure event depending on build and cause), so handle the
-- event form explicitly rather than trusting one shape.
local function fetchText(url)
    if not http or type(http.request) ~= "function" then
        return nil
    end

    local ok, requestId = pcall(http.request, url)

    if not ok or not requestId then
        return nil
    end

    local timerId = os.startTimer(REQUEST_TIMEOUT)

    while true do
        local event, eventUrl, response = os.pullEvent()

        if event == "http_success" and eventUrl == url then
            local readOk, body = pcall(response.readAll)

            pcall(response.close)

            if readOk and type(body) == "string" then
                return body
            end

            return nil

        elseif event == "http_failure" and eventUrl == url then
            return nil

        elseif event == "timer" and eventUrl == timerId then
            -- Out of time. The request may still complete later; its event is
            -- discarded harmlessly by whichever loop is running by then.
            return nil
        end
    end
end

-- Public: asks the published version.txt what the latest release is.
-- Stores and returns it on success, returns nil on any failure at all.
--
-- `versionURL` is injectable so tests do not need a network.
local function fetchLatestVersion(versionURL)
    local body = fetchText(versionURL or configModule.VERSION_URL)

    if not body then
        return nil
    end

    local parsed = parseVersion(body)

    if not parsed then
        return nil
    end

    -- Round-trip through the digits so the stored value is normalised
    -- ("3.1" rather than "3.1\n") before anything displays it.
    local cleaned = body:gsub("%s+", "")

    latestVersion = cleaned

    return cleaned
end

-- Public: the once-per-boot check.
--
-- Returns:
--   updateAvailable (boolean)  true only when a strictly newer version exists
--   latest          (string)   the newest version seen, or nil
--
-- Never throws. Respects config.checkForUpdates. Intended to be called once at
-- startup and then ignored; callers must not depend on it succeeding.
local function check()
    if not configModule.config.checkForUpdates then
        return false, nil
    end

    local current = configModule.VERSION
    local latest = fetchLatestVersion()

    if not latest then
        return false, nil
    end

    return isNewer(latest, current), latest
end

-- Public: the version this code is running.
local function currentVersion()
    return configModule.VERSION
end

-- Public: the newest version seen so far, or nil if never successfully read.
local function getLatestVersion()
    return latestVersion
end

-- Public: true when the latest known version is newer than the running one.
-- Answerable without a network, so it is safe for the monitor to call on every
-- redraw.
local function isUpdateAvailable()
    return isNewer(latestVersion, configModule.VERSION)
end

return {
    VERSION_URL = configModule.VERSION_URL,
    parseVersion = parseVersion,
    compareVersions = compareVersions,
    isNewer = isNewer,
    fetchLatestVersion = fetchLatestVersion,
    check = check,
    currentVersion = currentVersion,
    getLatestVersion = getLatestVersion,
    isUpdateAvailable = isUpdateAvailable
}
