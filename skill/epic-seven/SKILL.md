---
name: epic-seven
description: Inspect Epic Seven heroes, equipment stats/Gear Score, inventory cleanup, gear enhancing, and Secret Shop screens on macOS using e7ctl via bash paired with view_image.
---

# Epic Seven Bridge (`e7ctl` + `view_image`)

Use the `e7ctl` CLI via `bash` together with `view_image` to inspect and safely interact with the live Epic Seven window on macOS.

## First-Step Checklist

1. Run `e7ctl status` to confirm `screenRecordingPermission`, `accessibilityPermission`, and `windowFound`.
2. Run `e7ctl inspect` to see the current screen (`inventory`, `enhanceEquipment`, `manageEquipment`, `heroDetails`, or `secretShop`), currencies, parsed stats/gear card (`itemLevel`, `enhanceLevel`, `isLocked`), `swapPreview` (on Manage Equipment), and clickable button rects.
3. Whenever you need to visually confirm details — lock icons, rarity borders, set icons, or unexpected popups — capture an image and inspect it with `view_image`:
   - Full window: `e7ctl screenshot --out /tmp/e7-screen.jpg` → `view_image(path: "/tmp/e7-screen.jpg")`
   - Selected gear card: `e7ctl read-equipment --save-card /tmp/e7-card.jpg` → `view_image(path: "/tmp/e7-card.jpg")`

## Command Reference

Read-only inspection (also safe with `e7ctl --read-only ...`):
- `e7ctl status` — permissions + Epic Seven window frame
- `e7ctl inspect [--save-screenshot /tmp/e7.jpg]` — full `ScreenInspection` JSON
- `e7ctl read-hero` — structured `HeroStats` (`cp`, all 9 stats + gear bonus, active sets)
- `e7ctl read-equipment [--save-card /tmp/e7-card.jpg]` — `EquipmentCard` (or `EnhanceScreenState`) with `itemLevel`, `enhanceLevel`, `isLocked`, printed `equipmentScore`, and Fribbels `estimatedGearScore`
- `e7ctl read-swap-preview` — on Manage Equipment with a candidate piece selected, prints `newCP`, `cpDelta`, and signed deltas for all 9 stats
- `e7ctl history [--csv /tmp/e7-history.csv]` — lifetime Secret Shop drop rates (`BM / 1k SS`, `Mystic / 1k SS`) and recent session records
- `e7ctl ocr [--crop x,y,w,h] [--fast]` — raw normalized OCR tokens
- `e7ctl screenshot [--out /tmp/e7.jpg] [--crop x,y,w,h]` — capture JPEG for `view_image`

Interactive navigation & batch automation:
- `e7ctl focus` — bring Epic Seven to front
- `e7ctl select-slot <inventory|manage> <row> <col> [--save-card /tmp/e7-card.jpg]`
  - Inventory grid: `5` cols (`0..4`) × `4` rows (`0..3`)
  - Manage Equipment grid: `8` cols (`0..7`) × `3` rows (`0..2`)
- `e7ctl scan-inventory [--count 20] [--screen inventory|manage] [--out /tmp/e7-inv.json]` — sweeps tiles across pages and returns `InventoryScanReport` with `keep`, `speedCheck`, `rollCandidate`, and `extractOrSell` tags
- `e7ctl scan-heroes [--count 20] [--out /tmp/e7-heroes.json]` — walks the Hero Details roster and exports unique `HeroStats`
- `e7ctl click-text "<label>" [--region x,y,w,h] [--wait-ms 350]` — OCR-locate and click a button, returning fresh `ScreenInspection` JSON
- `e7ctl click <x> <y> [--wait-ms 300]` — click normalized `[0, 1]` window coords
- `e7ctl drag <fromX> <fromY> <toX> <toY> [--wait-ms 350]` — smooth ease-out scroll drag
- `e7ctl enhance-once --confirm` — on Enhance Equipment, clicks `Auto Select` + `Enhance` once and returns `{ before, after }`
- `e7ctl roll-gear --mode <speed|score> --target <3|6|9|12|15> [--max-steps 4] [--min-gold 500000] --confirm` — automated step-by-step speed-checker / score-checker
- `e7ctl reroll-shop --max-skystones <n> [--min-gold 500000] [--no-covenant] [--no-mystic] [--friendship] [--scroll drag|wheel] --confirm` — runs Secret Shop reroller headlessly and saves session history

## Mandatory Safety Rules

- **Never touch locked gear.** Always verify `isLocked == false` (and confirm via `view_image` on `--save-card` before any destructive cleanup). Never click Unlock automatically.
- **Ask before destructive or spending actions.** Present the exact item list, gold/charm budget, or Skystone budget to the user and get explicit approval before passing `--confirm-destructive` or `--confirm`.
- **Respect `--read-only` & failsafes.** Never bypass `--read-only`, and remind the user they can abort anytime by moving the mouse cursor to the top-left corner of the screen (`x < 12, y < 12`).
