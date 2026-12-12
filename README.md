# Epic Seven Shop Reroller (macOS)

Native macOS SwiftUI floating HUD, CLI (`e7ctl`), and MCP server (`e7-mcp-server`) for Epic Seven — built with **zero external dependencies** using **ScreenCaptureKit**, **Apple Vision OCR**, and **CoreGraphics** (`CGEvent`).

## Features

- **Secret Shop Reroller HUD**:
  - Automatically scans and buys **Covenant Bookmarks** (184,000 Gold), **Mystic Medals** (280,000 Gold), and optional **Friendship Bookmarks** (18,000 Gold).
  - Configurable Skystone budget (`150`, `300`, `600`, `1000`, custom, or `∞`), minimum Gold reserve, minimum Skystone reserve, action/refresh settle delays, and scroll mode (drag or wheel).
  - Verifies Buy button color so already-purchased rows (`1/1`) are skipped.
  - Built-in **Test Scan** and **Test Scroll** buttons, plus macOS banner & sound notifications on completion.
- **Gear Roller HUD**:
  - Step-by-step enhancement on **Enhance Equipment** with **Speed Check** and **Score Check** policies (`+3`, `+6`, `+9` thresholds, target `+3..+15`, max steps, min Gold reserve).
  - Displays parsed substats, printed **Equipment Score**, and computed **Fribbels Gear Score**.
- **Drop Rate History**:
  - Automatically logs completed Secret Shop sessions to `~/Library/Application Support/E7ShopReroller/shop-history.json`.
  - Tracks lifetime `BM / 1k SS` and `Mystic / 1k SS` drop rates and exports session history to CSV.
- **CLI (`e7ctl`) & Agent Skill**:
  - Read-only and gated commands for screen inspection, Hero stats, Equipment cards, Manage Equipment swap previews, batch inventory/hero auditing, gear rolling, headless shop rerolling, and Episode stage auto-running (`run-episode`).
  - Includes a ready-to-use skill definition in [`skill/epic-seven/SKILL.md`](skill/epic-seven/SKILL.md).
- **MCP Server (`e7-mcp-server`)**:
  - Stdio JSON-RPC 2.0 server exposing 17 inspection and gated-control tools, with `--read-only` support.

## Requirements

- **macOS 14.0 (Sonoma)** or later
- **Epic Seven** open in its own window (PC/Mac client)
- If building from source: **Swift 6** / Xcode Command Line Tools (`swift build` / `swift test`)

---

## Download & Install (Prebuilt App)

1. Download the latest `E7ShopReroller-<version>-macos-*.dmg` (or `.zip`) from [**GitHub Releases**](https://github.com/WeiNyn/e7-shop-reroller/releases/latest).
2. Open the `.dmg` and drag **E7ShopReroller.app** into **Applications**.

### First Launch (Ad-Hoc Signed App / Gatekeeper)

Prebuilt releases are **ad-hoc signed** (not notarized with an Apple Developer ID). On first launch, macOS Gatekeeper will block opening the app until you clear the quarantine attribute or allow it manually:

```bash
xattr -cr /Applications/E7ShopReroller.app
```

Alternatively: Right-click `E7ShopReroller.app` → **Open** → **Open** (or go to **System Settings → Privacy & Security** and click **Open Anyway**).

### First-Time macOS Permissions

Grant both permissions so the app can read the Epic Seven window and perform clicks/scrolls:

1. **Screen Recording**: **System Settings → Privacy & Security → Screen & System Audio Recording** → enable **E7 Shop Reroller**.
2. **Accessibility**: **System Settings → Privacy & Security → Accessibility** → enable **E7 Shop Reroller**.

> **Upgrading tip:** Because releases are ad-hoc signed, replacing `E7ShopReroller.app` with a newer version may require toggling the **Screen Recording** and **Accessibility** switches off and back on once in System Settings.

---

## Quick Start & Safe Usage Checklist

1. Open **Epic Seven** and navigate to Garo's **Secret Shop** (or **Enhance Equipment** for the Gear tab).
2. Keep the Epic Seven window visible (not minimized). The HUD floats on top.
3. Verify the three status pills at the top of the HUD are green (`Screen`, `Control`, `E7 <W>×<H>`).
4. Click **Test Scan** to confirm `SecretShop=true`, Gold, Skystones, and `RefreshBtn=OK` are detected.
5. Click **Test Scroll** to confirm the shop list scrolls down cleanly to the bottom slots.
6. Set **Max Skystones** to a small test budget (e.g., `30` = 10 refreshes) for your first run before running larger sessions.

### Emergency Stop

Stop any running automation immediately via any of:
- Press **`Esc`** anywhere (global key monitor),
- Click **Stop (Esc)** in the HUD, or
- Move your mouse cursor to the **top-left corner** of the screen (`x < 12, y < 12`).

---

## Building from Source

```bash
git clone https://github.com/WeiNyn/e7-shop-reroller.git
cd e7-shop-reroller
./scripts/bundle-app.sh
open build/E7ShopReroller.app
```

Run unit tests:

```bash
./scripts/test.sh
```

Package a `.dmg`, `.zip`, and CLI/MCP tarball locally:

```bash
./scripts/package-release.sh 1.0.0
```

---

## CLI (`e7ctl`), Agent Skill & MCP Server

### Install `e7ctl` & Agent Skill

You can extract `e7ctl` and `e7-mcp-server` from the `e7-cli-mcp-*.tar.gz` release archive, or build and link them from source:

```bash
./scripts/install-cli.sh
```

This builds `build/e7ctl`, links it to `~/.local/bin/e7ctl`, and links `skill/epic-seven` to `~/.agents/skills/epic-seven`.

Common commands:
- **Inspection (read-only)**: `e7ctl status`, `e7ctl inspect`, `e7ctl read-hero`, `e7ctl read-equipment --save-card /tmp/e7-card.jpg`, `e7ctl read-swap-preview`, `e7ctl history [--csv /tmp/e7-history.csv]`
- **Batch Auditing**: `e7ctl scan-inventory --count 40`, `e7ctl scan-heroes --count 20`
- **Gated Automation**: `e7ctl select-slot`, `e7ctl roll-gear --mode speed --target 9 --confirm`, `e7ctl reroll-shop --max-skystones 300 --confirm`, `e7ctl run-episode --max-stages 5 --confirm`

Run `e7ctl --help` for the full command reference.

### MCP Server (`e7-mcp-server`)

Build the stdio MCP server binary:

```bash
./scripts/build-mcp.sh
```

Add it to your MCP client configuration (start with `--read-only` for safe inspection; remove `--read-only` to enable clicking, scrolling, grid navigation, and gated enhancement):

```json
{
  "mcpServers": {
    "epic-seven": {
      "command": "/path/to/e7-shop-reroller/build/e7-mcp-server",
      "args": ["--read-only"]
    }
  }
}
```

- **Read / Inspect Tools**: `e7_window_status`, `e7_screenshot`, `e7_ocr`, `e7_inspect_screen`, `e7_read_hero`, `e7_read_equipment`, `e7_read_swap_preview`, `e7_shop_history`
- **Action Tools (require omitting `--read-only`)**: `e7_focus_window`, `e7_click`, `e7_click_text`, `e7_drag`, `e7_select_grid_slot`, `e7_scan_inventory`, `e7_scan_heroes`, `e7_enhance_once` (`confirm: true`), `e7_roll_gear` (`confirm: true`)

---

## Disclaimer

Automated input violates Smilegate / Epic Seven's Terms of Service. Use at your own risk, keep reasonable delays, and avoid running unattended for extended periods.

## License

[MIT](LICENSE)
