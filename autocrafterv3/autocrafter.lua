--[[
    AE2 Auto Stock Crafter v3
    Installer / launcher.

    Copy this one file to the ComputerCraft computer and run it:

        autocrafter

    If the program is already installed it simply hands off to
    autocraftermain. Otherwise it downloads the file list below and installs it.

    This program deliberately uses only CC builtins (fs, http, shell, term,
    colors, os) and requires none of the program's modules, because they do not
    exist yet on a fresh computer.

    Disclaimer: This program was primarily written by AI.
]]

------------------------------------------------------------
-- FILE LIST
------------------------------------------------------------

-- Raw download URLs, one per entry in FILES, same order.
-- NOTE: placeholders. Fill these in with the raw links for the published v3
-- files before distributing. The installer refuses to run while they are unset.
local URLS = {
    "https://pastebin.com/raw/XXXXXX", -- autocraftermain.lua
    "https://pastebin.com/raw/XXXXXX", -- autocrafter/config.lua
    "https://pastebin.com/raw/XXXXXX", -- autocrafter/util.lua
    "https://pastebin.com/raw/XXXXXX", -- autocrafter/peripheral.lua
    "https://pastebin.com/raw/XXXXXX", -- autocrafter/bridge.lua
    "https://pastebin.com/raw/XXXXXX", -- autocrafter/logic.lua
    "https://pastebin.com/raw/XXXXXX", -- autocrafter/gui/common.lua
    "https://pastebin.com/raw/XXXXXX", -- autocrafter/gui/items.lua
    "https://pastebin.com/raw/XXXXXX", -- autocrafter/gui/monitor.lua
    "https://pastebin.com/raw/XXXXXX", -- autocrafter/gui/settings.lua
    "https://pastebin.com/raw/XXXXXX", -- autocrafter/gui/menu.lua
    "https://pastebin.com/raw/XXXXXX"  -- CHANGELOG.md
}

local FILES = {
    "autocraftermain.lua",
    "autocrafter/config.lua",
    "autocrafter/util.lua",
    "autocrafter/peripheral.lua",
    "autocrafter/bridge.lua",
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
    "autocrafter/logic.lua",
    "autocrafter/gui/common.lua",
    "autocrafter/gui/items.lua",
    "autocrafter/gui/monitor.lua",
    "autocrafter/gui/settings.lua",
    "autocrafter/gui/menu.lua"
}

local MAIN = "autocraftermain"
local CHANGELOG = "CHANGELOG.md"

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

local function ensureDir(path)
    if path ~= "" and not fs.exists(path) then
        fs.makeDir(path)
    end
end

local function dirOf(path)
    return path:match("^(.*)/[^/]*$") or ""
end

-- Downloads every file to "<name>.tmp" first. Nothing is renamed into place until
-- all downloads have succeeded, so an interrupted install can never leave a
-- half-present tree that would trip the isInstalled() check on the next run.
local function downloadAll()
    local failures = {}

    for i, path in ipairs(FILES) do
        local url = URLS[i]
        local tmp = path .. ".tmp"

        -- Remove any leftovers from a previous aborted run.
        if fs.exists(tmp) then
            fs.delete(tmp)
        end

        local ok, err

        if type(url) ~= "string" or url:find("XXXXXX", 1, true) then
            ok, err = false, "placeholder URL not configured"
        else
            ensureDir(dirOf(path))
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

    handOff()
    return
end

-- Install mode -------------------------------------------------------------

print("AE2 Auto Stock Crafter v3 - installer")
print()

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
print("Download " .. #FILES .. " files from the configured URLs?")
print("Press Y to install, any other key to cancel.")

local _, confirm = os.pullEvent("key")

if confirm ~= keys.y then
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