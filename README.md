# ClassicConsoleGamepadUI

Gamepad support for **WoW Forever (`16001`)**, with the classic look and feel.

I wanted Gamepad Mode with both controller and keyboard-and-mouse UI working side by side on screen, keeping Blizzard's native controller controls intact and adding radial wheels, spell flyouts, and an on-screen keyboard where the game leaves gaps.

> **Version `0.1.0-alpha.93`** — Alpha: expect occasional quirks while Blizzard actively iterates on Gamepad Mode behaviour.

## Compact mode (best for Xbox gamepad)

![1](https://github.com/user-attachments/assets/19bbc0d2-2a85-47e0-8dbf-571e4d98240d)

## Classic mode

![4](https://github.com/user-attachments/assets/b2f037a4-de36-43ad-8367-776f567c6661)

[https://github.com/user-attachments/assets/981190c8-374b-48dc-9a8c-b1337b2b1fcb](https://github.com/user-attachments/assets/981190c8-374b-48dc-9a8c-b1337b2b1fcb)

<span><iframe width="560" height="315" src="https://www.youtube.com/embed/xnfZ59Imkpo?si=RcfGnj8gyH9PZg7E" frameborder="0" allowfullscreen=""></iframe></span>

## What it does

### Classic Action Bars & Combat UX
- **Classic action bars with controller prompts** — Shows `X`, `Y`, `B`, `A`, `LT`, `RT`, `LT+RT`, and `LB`/`RB` glyphs directly on slots, plus a `P2`/`P3` page badge and **macro names along the bottom edge** (`showMacroNames` on the **Prompts** tab, enabled by default across all 8 locales, lifted above keyboard key hints when both are shown).
- **Compact (8 slots) or Full (12 slots)** — In Compact mode, an optional **LT+RT active-cooldown mini-strip** (`compactBothCD`, on by default) shows cooldowns for the hidden `LT+RT` layer. Optional **D-pad First** (`crossFirst`) and **Keep L2+R2 Together** (`groupBoth`).
- **Full mouse, drag-and-drop & keyboard support** — Scale bars `50–150%`, show/hide left & right gryphons, and mirror third-party button text (e.g. damage numbers) on classic slots.
- **Out-of-range & resource tinting** — Red tint on out-of-range icons/labels plus a **classic red corner dot** when keyboard key hints are hidden (fallbacks across `C_ActionBar.IsActionInRange`, `IsActionInRange`, spell/macro/item range APIs, and `RangeIndicator` color, updating instantly on target switch via `PLAYER_TARGET_CHANGED`), blue tint when low on resources, grey tint when unusable.
- **Optional: Share the keyboard's action bars (`padKeyboard`, off by default)** — Makes controller buttons execute your keyboard bars (page 1) so spells & macros stay in the same slots on both devices, with combat-safe `SettingsPanel` recovery and auto-yield to targeting/shortcuts radial bars.
- **Spell flyouts & action editor sync** — Single-spell flyouts cast directly; multi-spell keyboard-bar flyouts open a secure gamepad popup (up to **24 spells**, **2-column wrapping past 10**, cooldown sweeps with secret-value support, and 2D `D-pad` + `A`/`B` navigation, auto-hidden in combat); native radial flyouts reposition cleanly above classic slots. Syncs spells, items, macros, flyouts, mounts, pets, companions, equipment sets, and emptied slots with Blizzard's action editor.
- **Auto Attack Start-Only (`attackStart`, off by default)**, **Hover-to-Bind overlay** (bind keyboard chords directly over slots, `StanceBar`, or `PetActionBar`), and **Keymap window (`/cgp keys`)** to map keyboard keys (QWERTY/QWERTZ/AZERTY, `F1–F12`, mouse buttons, modifiers) to bar slots 1–36.

### Radial Action Wheels & Dynamic Wheels *(optional, off by default)*
- **5 × 12-slot radial wheels** mapped onto WoW action bars 4–8 (Wedge style with `Wedge30.tga` or Round style), configurable scale/slot size/position/backdrop opacity (`15–100%`), Hold or Toggle mode with release-latch bar, `LB`/`RB` wheel paging (works in combat), and optional **`R3 + D-pad` (W1–4) & `L3 + X` (W5)** combos or custom keyboard/mouse/gamepad keybinds. Preview exits automatically on entering combat.
- **Selective camera-stick blocking** — Keeps movement or camera responsive without clobbering `GamePadCameraYawSpeed`/`PitchSpeed` CVars.
- **In-wheel flyout sub-wheels**, cooldown sweeps, counts, out-of-range/resource tints, and **`UsefulPlatesAndTooltips_API` (`SpellDamageInfo`)** damage/healing numbers bridge.
- **Mini-Wheels Dock** — Displays all 5 wheels beside SpellBook, Bags (Blizzard + **PadBag**/`PadBagPanel`, **Baganator**, **BetterBags**, **Bagnon**, **Combuctor**, **ArkInventory**, **ElvUI**, **AdiBags**, **LiteBag**), **MacroFrame** (with *Pick up macro* button), Collections, and Character windows, with optional `LT`/`RT` focus navigation.
- **Dynamic Wheels** — Auto-fills assigned wheels out of combat for **Food & Drink** (level-filtered, mana-class split), **Usable Items** (equipped trinkets, potions, usable quest items, bandages, Hearthstone), **Professions** (all 6 slots), and **Pet** (pet bar + active pet spells), with anti-loop protection, rejected-item tracking, and 4s double-click overwrite confirmation.

### Classic HUD, Edit Mode & Quality of Life
- **Repositions & scales Blizzard's stock frames** — Individual toggles for Bags, Experience/Status bars (nudges default position only on overlap when off), Shaman Totem bar, and Micro Menu (hideable); optional `moveUnitFrames` (off by default) remembers custom `Player`/`Target`/`Focus` Edit Mode placements separately for Gamepad Mode.
- **Dedicated Edit Mode boxes** — Move **"Classic Action Bars"** and **"Gamepad Legend"** with drag or `1pt` / `Shift+10pt` nudge arrows, plus legend frame/shade controls and experimental `moveLegend` (off by default).
- **Party/Pet/Assist/Focus portraits** on the `L1` + D-pad targeting bar, and **controller hints in micro menu tooltips**.
- **Easy item deletion (`X, X, A, A`)** — Concurrent popup tracking with combat auto-hide.
- **Item shuffling sound muting (`Quiet.lua`)** — Automatically silences Dynamic-wheel write sounds (`quietDynamic`, on by default) plus optional `muteItemSounds` (off by default) and `/cgp sound` diagnostics.
- **Keyring button guard** — Prevents crashes/confusion from the WoW Forever `shownSlots` Keyring bug.
- **Settings window with 5 tabs** — **Bars**, **Controls**, **Prompts**, **Interface**, **Keyboard** (usable with controller; master enable switch + language dropdown at top; **`Reset all settings`** in the **footer** with 4s double-click confirm, preserving language & learned words).
- **8 languages** — `enUS` (default), `deDE`, `plPL`, `frFR`, `esES`, `itIT`, `ptBR`, `koKR` (or `auto`).

## On-screen keyboard

![image](https://media.forgecdn.net/attachments/description/1762139/description_a1d9b32a-11f5-4b12-bb4c-7a55ad00e177.png)

![image](https://media.forgecdn.net/attachments/description/1762139/description_330a21ec-c935-4dfd-8efd-f5255e99a8f2.png)

Works on **any focused non-password, non-secure `EditBox`** — chat, whisper tabs, Guild/Communities, Mail, Macro editor, StaticPopups, and addon boxes (explicitly excludes Blizzard Settings, Edit Mode, Game Menu, AddonList, KeyBindingFrame, and search boxes).

- **Modes:** Full keyboard (`abc`) or phone-style T9 (**Tap** `t9`, **Smart** `t9p`, **Hybrid** `t9h` default). **Korean** uses two-set Hangul (두벌식) syllable composition (`fullOnly` — no T9 toggle, includes `한/영` Latin toggle).
- **Native send & controls:** `X` binds directly to Blizzard's native send button (`InputFunctionBindingButton_PAD1`) when chat footer is open and buffer is empty; `Y` adds space/accepts suggestion; `LB`/`RB` cycles word suggestions; `LT` Shift/Caps; `RT` Delete; `B` closes; transparency slider (`0–90%`).
- **Word suggestions & learning:** Ranks your own typed words, chat/quest/gossip words seen in your client language, built-in seeds, and optional **WordHunterWoW** dictionaries — **`QuestEN`** (English) and **`DictionaryProviders`** (`DE`, `FR`, `ES`, `IT`, `PT` only; not `PL`/`KO`). Reset anytime in the **Keyboard** tab.

## Moving frames

- **Classic Action Bars & Gamepad Legend:** Open Edit Mode in Gamepad Mode, drag the box or use nudge arrows (`Shift`: 10pt). Reset with `/cgp resetbars` / `/cgp resetlegend`.
- **Player / Target / Focus:** Enable *Move unit frames* in Settings first, then drag and save in Edit Mode (`/cgp resetframes` resets).

## Commands (`/cgp` or `/classicconsolegamepadui`)

- `/cgp` (`settings`, `options`) — Toggle Settings window (also under **Options → AddOns**)
- `/cgp on` / `/cgp off` — Toggle the addon on/off
- `/cgp native` / `/cgp classic` — Session-only toggle between native and classic action bars
- `/cgp keyboard` (`kb`) — Toggle keyboard; subcommands: `abc`, `t9`, `tap`, `smart`, `hybrid`, `<en|de|pl|fr|es|it|pt|ko>`, `words`, `forget`, `debug`
- `/cgp keys` (`keymap`) — Open keyboard-to-bar-slot mapping window
- `/cgp language` (`lang`) `<en|de|pl|fr|es|it|pt|ko|auto>` — Set interface language
- `/cgp bindings` — Opens Keybindings directly outside Gamepad Mode (prints route in Gamepad Mode)
- `/cgp edit` — Prints native gamepad action editor keybind / command
- `/cgp wheels` (`wheel`) — Toggle Fill-the-wheels editor; subcommands: `diag`, `sticks`, `reset`, `unfocus`, `focus`, `safe`, `trace`, `pet`, `cd`, `dyn [retry]`
- `/cgp sound` (`quiet`) — Status or `on` / `off` / `test` / `listen [seconds]`
- `/cgp perf` — Opt-in profiler: `on`/`start`, `off`/`stop`, `reset`, `slow`
- `/cgp resetframes` / `/cgp resetbars` / `/cgp resetlegend` — Reset positions
- `/cgp taint` / `/cgp status` / `/cgp debug` — Taint scanner, state summary, and debug overlay
- Extra diagnostics: `/cgp pad`, `/cgp padtest`, `/cgp bindtest`, `/cgp clicks`, `/cgp legend`, `/cgp fonts`, `/cgp scale`

## Companion Addons (Pad Suite)

Pairs seamlessly with **[BagPad](https://www.curseforge.com/wow/addons/bagpad)** (`PadBagPanel` supported by Mini-Wheels Dock), **[MailPad](https://www.curseforge.com/wow/addons/mailpad)**, and **[BankPad](https://www.curseforge.com/wow/addons/bankpad)** — all three automatically detect and yield to `ClassicConsoleGamepadUI`'s on-screen keyboard!

## Steam Deck, Install & Problems

- On Steam Deck, use Compact (8-slot) bars, or Full (12-slot) bars if back buttons are mapped to keys.
- Extract into `_forever_\Interface\AddOns\ClassicConsoleGamepadUI`. Remove any old `ClassicGamepad` folder. **Incompatible with `ControllerForever`, `ConsolePort`, and `ClassicGamepad`.**
- Turning Gamepad Mode off restores the normal UI.
- Report bugs on GitHub with `/cgp status`, `/cgp taint`, and BugSack output if available.

License: All Rights Reserved — see `LICENSE`. Source: [https://github.com/Ironship/ClassicConsoleGamepadUI](https://github.com/Ironship/ClassicConsoleGamepadUI)
