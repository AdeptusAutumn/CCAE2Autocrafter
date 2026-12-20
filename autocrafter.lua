--[[
    AE2 Auto Stock Crafter v3.4
    Installer / launcher.

    Copy this one file to the ComputerCraft computer and run it:

        ac_install

    Save it under a name that is NOT "autocrafter": the program installs its
    own "autocrafter" folder, and a file of that name would be in the way.

    If the program is already installed it checks version.txt and offers an
    update if a newer version is published; otherwise (or if you decline) it
    hands off to autocraftermain. If it is not installed it downloads the file
    list below and installs it.

    This program deliberately uses only CC builtins (fs, http, shell, term,
    colors, os) and requires none of the program's modules, because they do not
    exist yet on a fresh computer.

    Disclaimer: This program was primarily written by AI.
]]

------------------------------------------------------------
-- FILE LIST
------------------------------------------------------------

-- Where the files are published. Each entry in FILES below is appended to this
-- to form its download URL, so the two lists can never drift out of sync.
-- Pinned to the main branch so users always install the current release. To pin a
-- fixed version instead, replace "main" with a tag or commit hash.
local BASE_URL = "https://raw.githubusercontent.com/AdeptusAutumn/CCAE2Autocrafter/main/"

local FILES = {
    "autocraftermain.lua",
    "autocrafter/config.lua",
    "autocrafter/util.lua",
    "autocrafter/peripheral.lua",
    "autocrafter/bridge.lua",
    "autocrafter/update.lua",
    "autocrafter/logic.lua",
    "autocrafter/gui/common.lua",
    "autocrafter/gui/items.lua",
    "autocrafter/gui/monitor.lua",
    "autocrafter/gui/settings.lua",
    "autocrafter/gui/menu.lua",
    "CHANGELOG.md"
}

-- Files that must all exist for the program to be considered installed.
-- CHANGELOG.md is intentionally excluded: a missing changelog never blocks launch.
local REQUIRED = {
    "autocraftermain.lua",
    "autocrafter/config.lua",
    "autocrafter/util.lua",
    "autocrafter/peripheral.lua",
    "autocrafter/bridge.lua",
    "autocrafter/update.lua",
    "autocrafter/logic.lua",
    "autocrafter/gui/common.lua",
    "autocrafter/gui/items.lua",
    "autocrafter/gui/monitor.lua",
    "autocrafter/gui/settings.lua",
    "autocrafter/gui/menu.lua"
}

-- Shown in the installer banner. Must be kept in step with the VERSION in
-- autocrafter/config.lua and with version.txt; the update decision itself is
-- made from version.txt versus the version recorded in the config, not from this.
local INSTALLER_VERSION = "3.4"

-- Published version string. Same file the installed program checks at startup,
-- so the two can never disagree about what is current. Deliberately NOT in FILES:
-- it is metadata about the release, not a file the program needs on disk.
local VERSION_FILE = "version.txt"

local MAIN = "autocraftermain"
local CHANGELOG = "CHANGELOG.md"
local CONFIG_FILE = "autocrafter.cfg"

local args = { ... }

------------------------------------------------------------
-- HELPERS
------------------------------------------------------------

local function isInstalled()
    for _, path in ipairs(REQUIRED) do
        if not fs.exists(path) then
            return false, path
        end
    end

    return true
end

local function dirOf(path)
    return path:match("^(.*)/[^/]*$") or ""
end

-- Creates a directory and any missing parents.
--
-- fs.makeDir does not create parents, and it THROWS instead of returning an
-- error, so both cases are handled here: without pcall one failure aborts the
-- whole install before the failure report is printed.
--
-- Returns true, or false plus a message the user can act on.
local function ensureDir(path)
    if path == "" then
        return true
    end

    if fs.exists(path) then
        if fs.isDir(path) then
            return true
        end

        -- Most common cause: the installer was saved with the same name as the
        -- program's own directory (e.g. a file called "autocrafter" next to the
        -- "autocrafter/" folder it needs). Say so plainly.
        return false, "a file named '" .. path ..
            "' is in the way; delete or rename it, then run the installer again"
    end

    local parent = dirOf(path)

    if parent ~= "" then
        local ok, err = ensureDir(parent)

        if not ok then
            return false, err
        end
    end

    local ok, err = pcall(fs.makeDir, path)

    if not ok then
        return false, tostring(err)
    end

    return true
end

-- Downloads every file to "<name>.tmp" first. Nothing is renamed into place until
-- all downloads have succeeded, so an interrupted install can never leave a
-- half-present tree that would trip the isInstalled() check on the next run.
local function downloadAll()
    local failures = {}

    for _, path in ipairs(FILES) do
        local url = BASE_URL .. path
        local tmp = path .. ".tmp"

        -- Remove any leftovers from a previous aborted run.
        if fs.exists(tmp) then
            fs.delete(tmp)
        end

        local ok, err

        if type(BASE_URL) ~= "string" or BASE_URL == ""
            or BASE_URL:find("XXXXXX", 1, true) then
            ok, err = false, "download base URL not configured"
        else
            local dirOk, dirErr = ensureDir(dirOf(path))

            if not dirOk then
                ok, err = false, dirErr
            else
                local response = http.get(url)

                if not response then
                    ok, err = false, "could not connect"
                else
                    local body = response.readAll()
                    response.close()

                    if not body or #body == 0 then
                        ok, err = false, "empty response"
                    else
                        local file = fs.open(tmp, "w")

                        if not file then
                            ok, err = false, "could not write " .. tmp
                        else
                            file.write(body)
                            file.close()
                            ok = true
                        end
                    end
                end
            end
        end

        if not ok then
            failures[#failures + 1] = { path = path, reason = err }
        end
    end

    if #failures > 0 then
        -- Abort before touching the real files.
        for _, path in ipairs(FILES) do
            local tmp = path .. ".tmp"
            if fs.exists(tmp) then
                fs.delete(tmp)
            end
        end

        return false, failures
    end

    -- Commit.
    for _, path in ipairs(FILES) do
        if fs.exists(path) then
            fs.delete(path)
        end
        fs.move(path .. ".tmp", path)
    end

    return true
end

local function handOff()
    if args[1] == "monitor" then
        shell.run("/" .. MAIN, "monitor")
    else
        shell.run("/" .. MAIN)
    end
end

-- Reads the version recorded in autocrafter.cfg.
--
-- Returns the version string, or nil when the config is missing, unreadable, has
-- no version field (v2 and earlier), or stores something that is not a string.
-- The literal number 3.1 would be a valid Lua number but never matches a parsed
-- version string, so numbers are accepted and converted.
local function readInstalledVersion()
    if not fs.exists(CONFIG_FILE) then
        return nil
    end

    local file = fs.open(CONFIG_FILE, "r")

    if not file then
        return nil
    end

    local contents = file.readAll()
    file.close()

    local ok, data = pcall(textutils.unserialize, contents)

    if not ok or type(data) ~= "table" then
        return nil
    end

    local version = data.version

    if type(version) == "number" then
        return tostring(version)
    end

    if type(version) == "string" then
        return version
    end

    return nil
end

-- Parses "3.1" into a comparable tuple; nil if malformed. Duplicated from
-- autocrafter/update.lua on purpose: this installer must not require any of the
-- program's modules, which on a fresh computer do not exist yet.
local function parseVersion(text)
    if type(text) ~= "string" then
        return nil
    end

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
        if not piece:match("^%d+$") then
            return nil
        end

        parts[#parts + 1] = tonumber(piece)
    end

    if #parts == 0 then
        return nil
    end

    return parts
end

local function compareVersions(a, b)
    local left, right = parseVersion(a), parseVersion(b)

    if not left or not right then
        return nil
    end

    for i = 1, math.max(#left, #right) do
        local l = left[i] or 0
        local r = right[i] or 0

        if l < r then
            return -1
        elseif l > r then
            return 1
        end
    end

    return 0
end

-- Fetches the published version string. Returns nil on any failure so callers
-- can treat "cannot tell" as "do not nag".
local function fetchLatestVersion()
    local ok, response = pcall(http.get, BASE_URL .. VERSION_FILE)

    if not ok or not response then
        return nil
    end

    local body = response.readAll()
    response.close()

    if type(body) ~= "string" then
        return nil
    end

    body = body:gsub("%s+", "")

    if not parseVersion(body) then
        return nil
    end

    return body
end

-- Arrow-key Yes/No prompt. Letter keys cannot be used: keys.y/keys.n are
-- physical US-layout keycodes, so on a German keyboard the key labelled Y sends
-- the code for Z. Arrows sit in the same place on every layout.
-- `default` is 1 for Yes, 2 for No.
local function askConfirm(question, default)
    local choice = default or 2
    local labels = { "Yes", "No" }

    while true do
        term.write(question .. "  ")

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
                return choice == 1
            elseif p1 == keys.q or p1 == keys.escape then
                return false
            end
        end

        local _, y = term.getCursorPos()
        term.setCursorPos(1, y)
        term.clearLine()
    end
end

-- Pre-flight: make sure no path component we need to write through is occupied
-- by a plain file.
--
-- The classic case is saving this installer as "autocrafter", which is also the
-- name of the program's own folder. fs.exists("autocrafter") is then true, so a
-- naive check would skip creating the folder and fail later with a confusing
-- "Access denied" from deep inside the download loop.
--
-- Returns nil when the layout is fine, or the offending path.
local function findBlockedDir()
    local checked = {}

    for _, path in ipairs(FILES) do
        local dir = dirOf(path)

        while dir ~= "" and not checked[dir] do
            checked[dir] = true

            if fs.exists(dir) and not fs.isDir(dir) then
                return dir
            end

            local parent = dirOf(dir)

            if parent == dir then
                break
            end

            dir = parent
        end
    end

    return nil
end

------------------------------------------------------------
-- MAIN
------------------------------------------------------------

term.clear()
term.setCursorPos(1, 1)

local installed, missing = isInstalled()

if installed then
    if not fs.exists(CHANGELOG) then
        print("Note: " .. CHANGELOG .. " is missing.")
        print()
    end

    -- Already installed. Ask GitHub once whether the published version is newer.
    -- Any failure (HTTP off, no network, malformed file) means "carry on and
    -- launch": this must never stand between the user and a working program.
    local current = readInstalledVersion()
    local latest = nil
    local updatable = false

    if http then
        latest = fetchLatestVersion()

        if latest and current then
            -- Strictly newer only. Equal versions, or a config with no version
            -- field at all, never prompt.
            updatable = compareVersions(latest, current) == 1
        end
    end

    if updatable then
        print("AE2 Auto Stock Crafter")
        print()
        print("Installed: v" .. current)
        print("Available: v" .. latest)
        print()

        if not askConfirm("Update now?", 1) then
            print()
            print("Skipping update.")
            print()
            sleep(0.7)
            handOff()
            return
        end

        print()
        print("Downloading...")

        local ok, failures = downloadAll()

        if not ok then
            term.clear()
            term.setCursorPos(1, 1)
            print("UPDATE FAILED - nothing was changed.")
            print()
            print("Could not download:")
            for _, failure in ipairs(failures) do
                print("  " .. failure.path)
                print("    " .. tostring(failure.reason))
            end
            print()
            print("Check your internet access, then run")
            print("the installer again.")
            print()
            print("Press any key to exit.")
            os.pullEvent("key")
            return
        end

        term.clear()
        term.setCursorPos(1, 1)
        print("Updated to v" .. latest .. ".")
        print()
        print("Starting...")
        sleep(0.5)

        handOff()
        return
    end

    handOff()
    return
end

-- Install mode -------------------------------------------------------------

print("AE2 Auto Stock Crafter v" .. INSTALLER_VERSION .. " - installer")
print()

local blocked = findBlockedDir()

if blocked then
    print("Cannot install: a file is using a name")
    print("this program needs for a folder.")
    print()
    print("  " .. blocked)
    print()
    print("Rename or delete that file, then run this")
    print("installer again. This often happens when")
    print("this installer was saved as 'autocrafter'.")
    print()
    print("Press any key to exit.")
    os.pullEvent("key")
    return
end

if not http then
    print("HTTP API is disabled on this computer.")
    print("Enable it in ComputerCraft's server config,")
    print("then run this installer again.")
    print()
    print("Press any key to exit.")
    os.pullEvent("key")
    return
end

print("The program is not installed yet")
print("(missing " .. tostring(missing) .. ").")
print()

if not askConfirm("Download " .. #FILES .. " files?", 2) then
    term.clear()
    term.setCursorPos(1, 1)
    print("Cancelled. Nothing was installed.")
    return
end

print()
print("Downloading...")

local ok, failures = downloadAll()

if not ok then
    term.clear()
    term.setCursorPos(1, 1)
    print("INSTALL FAILED - nothing was installed.")
    print()
    print("Could not download:")
    for _, failure in ipairs(failures) do
        print("  " .. failure.path)
        print("    " .. tostring(failure.reason))
    end
    print()
    print("Check the URLs and that this computer has")
    print("internet access, then run the installer again.")
    print()
    print("Press any key to exit.")
    os.pullEvent("key")
    return
end

term.clear()
term.setCursorPos(1, 1)
print("Installed " .. #FILES .. " files.")
print()
print("Starting...")
sleep(0.5)

handOff()