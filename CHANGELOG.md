# Changelog — AE2 Auto Stock Crafter

Newest first. In-game, view this with `edit /CHANGELOG.md`.

---

## v3.1

Update-awareness release. Crafting behaviour is unchanged.

- **The config now records the version that wrote it.** `autocrafter.cfg` gains a
  `version` field, stamped on load and saved once when it changes. This is what
  the update check compares against, and it is the hook a later release will use
  to detect and explain breaking config changes.
- **The program checks for updates at startup.** It fetches `version.txt` from
  the repository and, if that is newer, shows a yellow `Update available!` on the
  external monitor's title line (shortening to `Update!` or `!` on narrow
  monitors) and prints a notice in the terminal.
- **The installer offers an update when a newer version is published.** It asks
  with the same arrow-key Yes/No prompt, downloads with the usual all-or-nothing
  swap, and never touches `autocrafter.cfg`. Declining still launches the
  installed version.
- **New Settings entry: Check for Updates (On/Off)**, default On. This
  deliberately does not re-check when toggled; it applies from the next start.
- The update check **fails silently and is bounded**: if the HTTP API is off, the
  network is down, or the file is unreadable or malformed, nothing happens and
  the program starts as before. It cannot delay startup by more than a few
  seconds and can never block crafting.
- Fixed: a stored Monitor Scale that `setTextScale` rejects (possible in a
  hand-edited or legacy config) was silently ignored on init while the renderer
  normalised it. Both paths now normalise.

---

## v3

Refactor release. Crafting behaviour is unchanged; the program is now split into
modules so it can grow. New features beyond the refactor:

- **Split into multiple files** — ME-side logic (`config`, `bridge`, `logic`) is
  separated from the GUI (`gui/*`), so new screens can be added without touching
  the crafting code.
- **Left/Right arrows replace PgUp/PgDn** for paging in every list and in the
  live monitor. PgUp/PgDn are no longer bound.
- **Monitor Scale setting** — the external monitor's text size is now adjustable
  in Settings (0.5x to 5.0x), including while the monitor is disabled. Only the
  values ComputerCraft accepts are ever used.
- **Touch controls on Advanced Monitors** — the monitor footer shows
  `Slideshow | < | >`. Clicking `<`/`>` flips the page and stops the slideshow;
  clicking `Slideshow` toggles auto-rotation (green = on, red = off). The setting
  is remembered. Monochrome monitors keep the previous behaviour.
- **Search in Remove Item** — the same S/C search the Add screen has.
- **Installer** — one small file to copy; it downloads the rest if the program
  isn't installed yet, and never half-installs.
- **Changelog moved out of the source** into this file.
- Added the AI-authorship disclaimer to the program header.

---

## v2

- Fixed error when opening live monitor without an external monitor
  or with no configured items
- Detects failed crafting jobs (missing ingredients / no free CPU)
  instead of silently reporting "REQUESTED"
- Automatically resumes crafting when missing items are added
- Added pagination and scrolling to all menus and monitor displays
- Fixed search function typing 's' into the search input
- Monitor prioritizes displaying currently crafting items
- Optional external monitor support with automatic multi-page rotation
- Startup script installer (off by default, auto-starts monitoring)
- Minimum and maximum threshold support

---

## v1

The original release: a single-file auto-stock crafter for AE2 via the Advanced
Peripherals ME Bridge.

- Terminal-only interface, fixed 12 items per page, no scrolling beyond that
- One stock threshold per item (raised to a separate minimum/maximum in v2)
- Craft requests sent without verifying that the job actually started
- No external monitor support
- No startup installer
- Add-item screen had no search

Each of the above is what v2 went on to add or fix.