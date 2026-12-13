# Changelog history (archived)

This file preserves the changelog that used to be embedded in the program source,
before it was moved to `autocrafterv3/CHANGELOG.md` in v3.

The v2 block below is copied **verbatim** from the header comment of
`autocrafterv2.txt` (lines 12–23). It is retained as-is, including its original
indentation.

---

## v2 — verbatim from `autocrafterv2.txt` lines 12–23

```
    Improvements in v2:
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
```

---

## v1 — summary written for this archive (not a copy)

`autocrafterv1.txt` never had a changelog section, so there is nothing to
preserve verbatim. The following is newly written prose describing what v1
contained, derived from reading the v1 source:

v1 was the initial single-file release. It provided the core loop only: a terminal
menu for adding, editing and removing items, and a live monitor that compared each
configured item's stock against a single threshold and requested a craft when it
fell short. It had a fixed page size, no scrolling past the first page of items,
no external-monitor support, no startup installer, no search on the add screen,
and no verification that a craft request had actually been accepted — a request
that failed silently still displayed as pending. It stored one `threshold` per
item, which v2 split into separate minimum and maximum values while keeping the
old field readable for migration.
