# ClassicConsoleGamepadUI — Architecture

A flat, zero-framework WoW Forever (`Interface: 16001`, Lua 5.1) addon that presents a Classic-style action bar HUD, radial spell wheels, and an on-screen gamepad keyboard on top of Blizzard's native `Blizzard_GamepadActionBars` without mutating or tainting Blizzard's protected action frames.

For Blizzard API and native UI source contracts inspected against client build `1.60.1 (70450)`, see [`docs/implementation.md`](docs/implementation.md).

---

## Core Design Principles

1. **KISS & Single-Responsibility Modules** — Each file owns one clear concern (typically 100–650 lines). Complex subsystems (`Display`, `Input`, `Wheels`, `Options`, `Keyboard`, `Core`) split visual/UI code cleanly from secure combat handlers and diagnostics.
2. **DRY Shared Primitives (`Util.lua`)** — Secret-value guards, `securecallfunction` barriers, `UIParent` coordinate helpers, flyout spell resolution, key-chord capture/formatting, and plain-frame widget factories live in one place (`Addon.Util`) instead of being re-implemented per module.
3. **Strict Visual / Secure Separation** — Unprotected display frames never touch protected actions or combat-locked setters. Combat clicks and controller overrides live strictly inside `SecureHandler*` / `SecureActionButtonTemplate` modules (`Input.lua`, `WheelsInput.lua`, `KeyboardPad.lua`, `ItemDelete.lua`).
4. **Secret-Value & Taint Safety** — Runtime values that may be tainted or secret (`issecretvalue`) pass through `Util.IsReadable*` / `Util.UsableOf`; cooldowns forward Blizzard duration objects directly via `SetCooldownFromDurationObject`. Native Blizzard tables are never overwritten; integration uses post-hooks (`hooksecurefunc`) and `Util.Barrier`.
5. **Lua 5.1 Headroom** — Every module stays well under Lua 5.1's 200-local file limit (peak: 57 locals) and avoids global leaks (only `ClassicConsoleGamepadUIDB` and the two slash-command globals are written in `Core.lua`).

---

## Module Map & TOC Load Order

Files load strictly in [`ClassicConsoleGamepadUI.toc`](ClassicConsoleGamepadUI.toc) order and communicate through the shared `Addon` table (`local _, Addon = ...`):

| Layer | Files | Responsibility |
| --- | --- | --- |
| **Localization & Fonts** | `Locales.lua`, `Locales/*.lua`, `Hangul.lua`, `Languages.lua`, `Fonts.lua` | 8 UI locales (`enUS` fallback), keyboard typing tables (incl. Korean Hangul), and copied font objects (`CGPFont*`) for full Latin/Polish glyph coverage. |
| **Profiling & Shared Primitives** | `Perf.lua`, `Util.lua`, `Quiet.lua` | Opt-in `/cgp perf` profiler (`Perf.lua`), shared DRY helpers (`Util.lua`), and dynamic-write sound muting (`Quiet.lua`). |
| **Classic Bar Geometry & Mirror** | `Layout.lua`, `ButtonBindings.lua`, `Display.lua`, `DisplayLayout.lua` | Captures/restores Classic stock anchors (`Layout.lua`), resolves keyboard binding labels (`ButtonBindings.lua`), mirrors native gamepad action icons/cooldowns/highlights (`Display.lua`), and computes compact/cap/scale/translation geometry (`DisplayLayout.lua`). |
| **Secure Action Bar Input** | `Input.lua`, `InputFlyouts.lua` | Protected click hitboxes, restricted Lua snippets, keyboard-bar page resolution, and native flyout popup anchoring/diagnostics. |
| **Radial Wheels** | `Wheels.lua`, `WheelsInput.lua`, `WheelsHUD.lua`, `WheelsDock.lua`, `WheelsDiag.lua`, `Dynamic.lua` | Five 12-slot radial action/pet/flyout wheels (details below) plus automatic bag/profession/pet population (`Dynamic.lua`). |
| **HUD, Hints & Edit Mode** | `HUD.lua`, `MenuHints.lua`, `EditMode.lua` | Unit frames, chat clearance, gamepad legend placement (`HUD.lua`), micro-menu controller tooltips (`MenuHints.lua`), and Edit Mode mover overlays (`EditMode.lua`). |
| **Settings & Key Map** | `Options.lua`, `OptionsBind.lua`, `SettingsWindow.lua`, `KeyMap.lua`, `ItemDelete.lua` | Declarative control definitions & O(1) `byKey` lookup (`Options.lua`), hover-to-bind (`OptionsBind.lua`), plain-frame `/cgp` settings UI (`SettingsWindow.lua`), controller visual key map (`KeyMap.lua`), and easy-delete confirm (`ItemDelete.lua`). |
| **On-Screen Keyboard** | `Words.lua`, `WordSources.lua`, `Keyboard.lua`, `KeyboardPad.lua` | Learned + external lexicon suggestions (`Words*.lua`), plain-frame QWERTY/T9 keyboard (`Keyboard.lua`), and secure gamepad navigation/native-send bridge (`KeyboardPad.lua`). |
| **Diagnostics & Bootstrap** | `Diagnostics.lua`, `Core.lua` | Taint/blocked-action tracing and `/cgp status` (`Diagnostics.lua`), lifecycle event routing, `SavedVariables` setup, and declarative `/cgp` slash-command table (`Core.lua`). |

---

## Radial Wheels Architecture & Visual Styling

The radial wheel subsystem is decomposed into five focused files:

- **`Wheels.lua`** — Data model (5 wheels × 12 slots mapped onto native action bars 4–8), `ComboGlyphs`, flyout/pet slot synchronization, custom keybind storage, migrations, and lifecycle (`Refresh`, `Changed`, `Safe`, `Reset`, `Unfocus`).
- **`WheelsInput.lua`** — Restricted secure snippets (`MODIFIER_CLICK`, `FACE_CLICK`, `OPEN_BIND`, `CLOSE_BIND`, `CLOSE_WHEEL`, `PAGE_CLICK`, `CANCEL_CLICK`), stick-to-slot math (`SlotOf`), and the two-frame selective virtual-stick blocker (`eater` + `blocker`) that suppresses camera spin without interrupting movement.
- **`WheelsHUD.lua`** — Visual theme (`THEME`), floating radial HUD, slot frames, cooldown/usability state (`PresentSlot`), stick countdown latch, fill-mode editor, and tooltips.
- **`WheelsDock.lua`** — Mini-wheels drag-and-drop dock positioned beside SpellBook/Bags/MacroFrame/Collections with matching translucent styling (`PaintDockTheme`) and `GamepadMode.FrameControlsManager` focus integration.
- **`WheelsDiag.lua`** — Read-only `/cgp wheels diag` and `/cgp wheels cd` diagnostics.

### Layered Semi-Transparency Design

- **No Stacked Opaque Discs in Wedge Mode** — `WheelsHUD.lua` hides `hud.Rim` and `hud.Disc` whenever wedge style is active so the 12 `Textures/Wedge30.tga` sectors float cleanly over the game world with sharp `~3.8 px` parallel seams and smooth 256-level anti-aliased SDF edges.
- **Separated Surface vs. Master Opacity** — `wheelBackdropAlpha` (`0.15`–`1.00`, default `0.70`) scales only surface fills (wedges, whisper-light center hub, feathered 3-segment top/bottom banners, timer track, and dock background) while keeping spell icons, cooldown sweeps, and text at full legibility; `wheelAlpha` remains the master frame alpha.
- **Clear Selection Hierarchy** — Warm Classic gold highlight on the active wedge, a `3 px` gold icon bezel (`SelectRing`), subtle `1.10×` in-place radial scale pop (anchor-compensated so icons stay centered on `RADIUS = 128`), and a minimal dot marker on empty slots.

---

## Verification & Packaging

Packaging validates version parity (`Core.lua` vs. `ClassicConsoleGamepadUI.toc`) and compiles every runtime `.lua` file against **Lua 5.1** (`luac5.1 -p`):

```bash
python3 tools/package.py --output /tmp/cgp-build
```

To sync the exact runtime payload directly into a local WoW Forever `AddOns` folder with SHA-256 verification:

```bash
python3 tools/package.py --deploy
```
