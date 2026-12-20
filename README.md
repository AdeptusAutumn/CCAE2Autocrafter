# AE2 Auto Stock Crafter

A [CC:Tweaked](https://tweaked.cc) program that keeps an AE2 network stocked using
the **ME Bridge** from [Advanced Peripherals](https://docs.advanced-peripherals.de/).
It monitors configured items and requests autocrafts whenever stock drops below the
amount you set.

Made for **Minecraft 1.20.1** and **1.21.1**, on either the 0.7 or the 0.8
Advanced Peripherals ME Bridge API.

> **Disclaimer:** This program was primarily written by AI.

---

## Features

- **Automatic restocking** — each item has a minimum and a maximum. When stock
  falls below the minimum, the crafter requests enough to refill back up.
- **Failure detection** — a craft that doesn't actually start (missing ingredients,
  no free crafting CPU) is reported as an error instead of silently showing as
  "requested".
- **Automatic recovery** — once the missing ingredients appear, the crafter retries
  on its own.
- **Live monitor** — status view sorted so that problems come first: crafting jobs,
  then errors, then items below minimum, then everything OK.
- **External monitor support** — optional, with multi-page rotation and an
  adjustable text scale. A grey rule separates the items that need attention
  from the healthy ones.
- **Touch controls on Advanced Monitors** — tap to flip pages, tap to toggle the
  slideshow.
- **Search** — filter the add and remove lists by item name.
- **Runs on startup** — optional, off by default.
- **Update-aware** — the program tells you on the monitor when a newer version is
  published, and the installer offers to apply it. Never prompts you unattended.
- **Separate minimum / maximum thresholds** per item.

---

## Requirements

| | |
|---|---|
| Minecraft | 1.20.1 or 1.21.1 |
| Mod | CC:Tweaked |
| Mod | Advanced Peripherals 0.7 or 0.8 *(for the ME Bridge)* |
| Hardware | An Advanced Computer or better, adjacent to an ME Bridge |
| Optional | A Monitor; an **Advanced Monitor** unlocks the touch controls |

The ME Bridge must be attached to the computer as a peripheral. The program
accepts either peripheral type and picks the matching API automatically:

| Advanced Peripherals | Peripheral type | API used |
|---|---|---|
| 0.8 | `me_bridge` | `getCraftableItems`, `isCraftable`, `isCrafting`, job objects |
| 0.7 | `meBridge` | `listCraftableItems`, `isItemCraftable`, `isItemCrafting`, booleans |

If neither is found it exits with a clear message. The startup screen prints
which API generation was detected.

---

## Installation

The program is many files, so install it with the one-file installer.

**In game**, on the computer:

```
wget https://raw.githubusercontent.com/AdeptusAutumn/CCAE2Autocrafter/main/autocrafter.lua ac_install
ac_install
```

> **Do not save the installer as `autocrafter`.** The program creates its own
> folder called `autocrafter`, and a file with that name would block it. The
> installer detects this and tells you, but `ac_install` avoids it entirely.

That is all. The installer downloads the remaining files, and on later runs it
detects that everything is already present and starts the program immediately.

After installing, start the program with `autocraftermain`.

If your pack disables the HTTP API, either enable it in the CC:Tweaked server
config or copy the files across manually — mirror this repository's layout, so
`autocraftermain.lua` and the `autocrafter/` folder end up in the computer's
working directory.

> Re-running the installer downloads the current version from `main`. It never
> touches `autocrafter.cfg`, so your configured items are preserved.

---

## Usage

Run `autocraftermain`. The main menu offers:

1. **Start monitoring** — begin restocking and show the live status display
2. **Add craftable item** — search the network and configure an item
3. **Edit configured items** — change thresholds, toggle, or force a craft
4. **Remove configured item** — delete an item from the list
5. **Settings** — monitor, text scale, slideshow, startup
6. **Exit**

### Configuring an item

Pick an item from the craftable list, then set its **minimum** (craft when stock
falls below this) and **maximum** (refill up to this). The maximum must be at least
the minimum.

### Keys

| Screen | Keys |
|---|---|
| Menus | <kbd>↑</kbd>/<kbd>↓</kbd> select · <kbd>Enter</kbd> confirm · <kbd>Q</kbd> back |
| Item lists | <kbd>←</kbd>/<kbd>→</kbd> page · <kbd>S</kbd> search · <kbd>C</kbd> clear search |
| Live monitor | <kbd>↑</kbd>/<kbd>↓</kbd> scroll · <kbd>←</kbd>/<kbd>→</kbd> page · <kbd>R</kbd> refresh · <kbd>Q</kbd> quit |

### Settings

| Setting | Description |
|---|---|
| External monitor | Use an attached monitor for the status display |
| Monitor scale | Text size, `0.5`–`5.0`. Applies on the next monitor use |
| Slideshow | Auto-rotate monitor pages |
| Check for Updates | Ask GitHub at startup whether a newer version is published (default On) |
| Run on startup | Write `/startup.lua` so monitoring resumes on boot |

On an **Advanced Monitor** the footer shows `Slideshow | < | >`:

- `<` / `>` flip the page and **stop** the slideshow
- `Slideshow` toggles auto-rotation — green is on, red is off

---

## Files

| Path | Role |
|---|---|
| `autocrafter.lua` | Installer and launcher |
| `autocraftermain.lua` | Program entry point |
| `autocrafter/config.lua` | Config defaults, load/save, migration |
| `autocrafter/util.lua` | Shared helpers |
| `autocrafter/peripheral.lua` | Monitor discovery and setup |
| `autocrafter/bridge.lua` | ME Bridge queries |
| `autocrafter/update.lua` | Version comparison and the startup update check |
| `autocrafter/logic.lua` | Crafting decisions, status, polling |
| `autocrafter/gui/` | Terminal and monitor interface |
| `CHANGELOG.md` | Version history |
| `version.txt` | The published version number (repo only; not installed) |

Only `autocrafter.lua` needs to be copied by hand.

---

## Configuration file

Settings and items are stored in `autocrafter.cfg` in the computer's directory,
written by the program. It is a `textutils.serialize` table. Deleting it resets
the program to defaults.

Configs from older versions are migrated automatically on first run.

Each save records which version wrote the file in a `version` field. That is what
the update check compares against, and it is what a future release will use to
detect and explain breaking config changes.

---

## Updating

`version.txt` in the repository holds the current version. Two things read it:

- **The program**, once at startup. If the published version is newer it shows
  `Update available!` in yellow on the monitor's title line — shortened to
  `Update!` or `!` on narrow monitors — and prints a notice in the terminal. It
  never prompts, never updates itself, and never blocks: this is safe on a
  computer that runs unattended from `/startup.lua`.
- **The installer**, when you run it. If a newer version is published it asks
  with an arrow-key Yes/No prompt, then downloads and swaps the files the same
  all-or-nothing way as a fresh install. Declining still launches the installed
  version. `autocrafter.cfg` is never touched, so your items and settings carry
  over.

Either way the check is best-effort. With the HTTP API disabled, no network, or
an unreadable file, nothing happens and the program starts normally. Turn it off
entirely with **Settings → Check for Updates**.

To update by hand, just run the installer again — it is always safe to re-run.

---

## Troubleshooting

**"No ME Bridge found"** — the bridge is not attached as a peripheral. Check the
cable, and that the computer and bridge are adjacent. Advanced Peripherals 0.8
renamed the peripheral from `meBridge` to `me_bridge`; this program accepts both,
so the error means the computer genuinely cannot see it. Also check that the ME
Bridge is not disabled in the Advanced Peripherals config — 0.8 still wraps a
disabled bridge, and the program reports that case separately.

**Items show 0 stock after updating Advanced Peripherals** — 0.8 reports stack
sizes as `count` instead of `amount`; the program normalises both. Items
configured under 0.7 are still matched by name, but re-add them once to store
the new NBT hash if they have NBT variants (enchanted books, filled tanks).

**Item won't craft** — the network needs the recipe and its ingredients to be
available (or requestable) to an AE2 crafting CPU. If the CPU is busy or
ingredients are missing, the item is flagged with an error until that clears.

**Several crafts started for the same item / "WAITING CPU" with CPUs free** —
this was a bug in 3.3 and earlier, fixed in 3.4. Update with
`wget run https://raw.githubusercontent.com/AdeptusAutumn/CCAE2Autocrafter/main/autocrafter.lua`.
The program now records each craft it requests and will not request the same
item again while that job is still alive, even if the ME Bridge cannot see it.
If stock still does not recover, the item shows `RETRYING` and is retried with
a growing delay rather than filling the network with duplicate jobs.

**Lots of "RETRYING"** — an accepted job is ending without bringing stock up.
Usually the CPU has no room for the output, or something else is consuming the
item faster than it is crafted. Check the crafting CPU's co-processing and the
network's storage for the item.

**Monitor shows nothing** — enable it in Settings; confirm it is connected and,
for touch controls, that it is an *Advanced* monitor.

**Installer fails** — the HTTP API may be disabled, or the network may be
unreachable. The installer reports the file that failed and leaves nothing
half-installed.

---

## Legacy versions

The original single-file releases are in [`legacy/`](legacy/). Version 3 is the
current program.

## Development

Design notes are in [`docs/`](docs/). The project is Lua 5.1 (CC:Tweaked's
runtime) and is divided so that ME-side logic is independent of the interface.

## Licence

No licence is currently declared. If you intend to redistribute or adapt this
program, open an issue to discuss it.
