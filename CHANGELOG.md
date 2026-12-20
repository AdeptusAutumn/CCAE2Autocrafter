# Changelog — AE2 Auto Stock Crafter

Newest first. In-game, view this with `edit /CHANGELOG.md`.

---

## v3.4

Fix for the craft-request storm: the program queued the same job over and over
instead of recognising one it had already started, which could tie up every
crafting CPU in the network and then sit on "WAITING CPU".

- **One request per item, enforced by the program itself.** Deduplication used
  to depend entirely on the bridge's "is this crafting" query. When that query
  came back empty — a job still calculating, a job link the bridge had already
  purged, a CPU AE2 had not re-flagged yet — the program concluded nothing was
  running and requested the item again on the next poll, and the next. With 16
  free CPUs AE2 accepted every duplicate, so eight identical jobs for one item
  plus four each for two others filled the network; only then did everything
  report `cpu_busy` / "WAITING CPU". The program now records the requests it
  makes and will not send a second one for the same item while the first is
  alive. This holds even if the ME Bridge stops answering entirely.
- **Craft jobs are followed to completion.** On 0.8 the returned job object is
  kept and polled, so a request is released exactly when the job finishes,
  fails or is canceled — not on the first poll that fails to see it. A finished
  job is now detected before `isCraftingStarted`, which stays true after a job
  completes, so a completed job is no longer held as in-flight until timeout.
- **Backoff instead of hammering.** An item whose craft ends without bringing
  stock up is retried after 30 s, doubling per attempt (capped at 10 min),
  shown as `RETRYING`. Previously the identical request went out again
  immediately. "Waiting to retry" is also visible on the monitor.
- **A bridge that cannot answer is no longer read as "nothing is running".**
  `isCrafting` returns nil when the peripheral throws, which is distinct from a
  definite "no".
- **Request tracking survives the interface.** It lives in the logic module, so
  leaving the monitor and coming back does not forget crafts already running,
  and it is keyed by item rather than by list position, so adding, removing or
  reordering entries in Settings cannot transfer a running job to another item.
- Two new tunables in `autocrafter/config.lua`: `CRAFT_INFLIGHT_TIMEOUT` (how
  long an unconfirmed request is trusted, default 300 s) and
  `CRAFT_RETRY_BASE` / `CRAFT_RETRY_CAP` (retry backoff).

---

## v3.3

Advanced Peripherals 0.8 support. Runs unchanged on 0.7.

- **Works with the Advanced Peripherals 0.8 ME Bridge.** 0.8 renamed the
  peripheral from `meBridge` to `me_bridge`, which is why the program stopped
  finding the bridge at all. Both names are now accepted, and the API generation
  is detected from the peripheral's own methods rather than from a version
  string, so alpha builds that move functions around still work.
- **Per-call API shims.** `listCraftableItems` → `getCraftableItems`,
  `isItemCraftable` → `isCraftable`, `isItemCrafting` → `isCrafting`,
  `craftItem(filter)` → `craftItem(cpuName, filter)` returning a job object.
  The 0.7 calls are still used when they are the ones present.
- **Item stacks are normalised.** 0.8 reports stack size as `count` where 0.7
  used `amount`. Both fields are now mirrored onto every stack on the way in, so
  the GUI, the monitor and the stock logic only ever read `amount`.
- **Filters use NBT hashes instead of fingerprints.** 0.8 removed
  `fingerprint`; filters now carry `name` plus CC:T's `nbt` hash. Existing
  `autocrafter.cfg` entries that only have a fingerprint keep working — they
  fall back to matching by item name, and are upgraded when re-added.
- **Craft jobs report real failures.** 0.8's `craftItem` returns a job object
  that is still calculating when you get it. The program now watches it until it
  starts, fails or times out, and maps `MISSING_*` / `CPU_*` debug messages onto
  the existing `missing_ingredients` / `cpu_busy` error states. A job that is
  merely slow is treated as accepted instead of being reported as missing
  ingredients, so it is not re-requested on every poll.
- **A disabled ME Bridge is reported as such.** 0.8 wraps a bridge that is
  turned off in the mod config and exposes only `peripheralDisabled()`; the
  program now detects this and says so instead of crashing.
- The startup screen prints which API generation was detected.

---

## v3.2

Readability release. Crafting behaviour is unchanged.

- **The external monitor now draws a divider between problem items and OK
  items.** Everything that needs attention (crafting, errors, missing patterns,
  below-minimum stock) is listed above a grey dashed rule; the healthy items are
  below it. The divider only appears when both groups have something in them.
- Paging now counts text rows rather than items, so the divider costs exactly one
  line and can never push an item off the bottom of the monitor: when the rule
  lands on a page, the last item that would have fit moves to the next page.
  On a page that would otherwise open with the divider, the rule is dropped -
  the whole page is stocked items anyway.
- Fixed: an item with no crafting pattern but stock above its minimum was sorted
  into the healthy group and shown below the divider while still reading
  `NO PATTERN` in red and counting towards `Err:` in the summary line. Such
  items are now grouped with the errors, so the divider, the label and the
  summary agree.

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