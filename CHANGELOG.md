## 1.5.10 — 2027-01-02
- Fixed **Bleed Timers** (Rupture and Garrote) ignoring talent-extended durations in combat by prioritizing the live engine `LuaDurationObject` from `C_UnitAuras.GetAuraDuration('target', auraInstanceID)` over hardcoded base formulas, rendering secret remaining seconds via `SetFormattedText`, and re-fetching durations on `UNIT_AURA` updates (`RMSCombatTimers.lua`).
- Upgraded **Slice and Dice** to bind directly to the player's real `auraInstanceID` and `C_UnitAuras.GetAuraDuration('player', auraInstanceID)` in combat so talents, combo points, set bonuses, refreshes, and early cancellations all reflect the actual buff duration, and added Slice and Dice diagnostics to `/fra diag` (`ForeverRogueAlerts.lua`).
- Added `UNIT_AURA` refresh re-fetching for extended active buffs/debuffs in **Ability Timers** (`RMSAbilityTimers.lua`).

## 1.5.9 — 2026-12-29
- Changed **Ability Timers** to show only active remaining duration once an ability is used (hiding cooldown countdowns until ready) (`RMSAbilityTimers.lua`, `RMSRevamp.lua`).
- Added active target debuff duration tracking (Gouge, Kidney Shot, Cheap Shot, Blind, Sap, Expose Armor, Hemorrhage, Kick Silence) alongside active Rogue self-buffs (Blade Flurry, Adrenaline Rush, Evasion, Sprint, Cold Blood, Ghostly Strike, Vanish, Stealth) and discovered/custom spells (`RMSAbilityTimers.lua`).
- Added secret-safe WoW Forever `GetUnitAuraInstanceIDs` + `UNIT_SPELLCAST_SUCCEEDED` -> `GetAuraDuration` binding so combat buffs and target debuffs track real engine durations and clear immediately on expiry, cancel, target switch, early CC break, or `IMMUNE` (`RMSAbilityTimers.lua`).
- Updated the Ability Timers options tab to show `Self Buff` / `Target Debuff` labels and separate Self-buff and Target debuff color pickers (`RMSRevamp.lua`).

## 1.5.8 — 2026-12-29
- Added the **Ability Timers** module (`RMSAbilityTimers.lua`) with a scrollable checkbox options tab in `/fra` to easily enable or disable timers for Blade Flurry, Adrenaline Rush, Evasion, Sprint, Cold Blood, Ghostly Strike, Vanish, Preparation, Premeditation, Kick, Gouge, Kidney Shot, Blind, Feint, Distract, Stealth, plus automatic spellbook cooldown discovery and manual Spell ID / Name additions (`RMSAbilityTimers.lua`, `RMSRevamp.lua`, `ForeverRogueAlerts.toc`, `deploy.ps1`).
- Ability Timers displays active self-buff duration first, then cooldown countdown, with optional **Show ready in combat**, movable **Bars** or **Icons** display modes, 4 growth directions, and customizable colors/sizing (`RMSAbilityTimers.lua`, `RMSRevamp.lua`).
- Fixed Shank bar remaining-time text disappearing during secret in-combat cooldowns by passing `LuaDurationObject:GetRemainingDuration()` directly to `FontString:SetFormattedText`, and prevented stale fixed-digit timer cells when hiding or switching modes (`ForeverRogueAlerts.lua`).
- Applied the same secret-safe countdown text rendering to Slice and Dice and Ability Timers bars (`ForeverRogueAlerts.lua`, `RMSAbilityTimers.lua`).

## 1.5.7 — 2026-12-18
- Fixed Shank cooldown bar draining slower than the actual cooldown by preferring readable `LuaDurationObject` real-time durations, applying `cooldown.modRate` on timestamp fallbacks, and refreshing secret `SetTimerDuration` bars on full `SPELL_UPDATE_COOLDOWN` (`spellID == nil`) and player `UNIT_AURA` updates (`ForeverRogueAlerts.lua`).
- Added Shank cooldown diagnostics to `/fra diag` (`ForeverRogueAlerts.lua`, `RMSRevamp.lua`).

## 1.5.6 — 2026-12-17
- Added a rim-mounted, draggable minimap button (Left-click settings, Right-click Move/Preview) and WoW Forever Addon Compartment support (`ForeverRogueAlerts.lua`, `ForeverRogueAlerts.toc`).
- Updated the in-game title, chat prefix, and tooltips to `RogueSuiteLite`, and read the displayed version dynamically from the TOC metadata instead of a hardcoded string (`RMSRevamp.lua`, `ForeverRogueAlerts.lua`, `ForeverRogueAlerts.toc`).
- Added `/roguesuite` and `/fra minimap` slash commands.

## 1.5.5 — 2026-12-17
- Fixed Slice and Dice and ability icon box/ring outlines staying visible when the icon is hidden (`ForeverRogueAlerts.lua`).
- Kept the Shank tracker visible throughout combat regardless of target range (`ForeverRogueAlerts.lua`).

## 1.5.4 — 2026-12-15
- Fixed Shank cooldown bar staying black while on cooldown and snapping full when ready (`ForeverRogueAlerts.lua`).
- Fixed Rupture and Garrote bleed timers in WoW Forever by supporting all spell ranks, localized spell names, non-GUID target checks, and secret-safe aura/duration tracking (`RMSCombatTimers.lua`).
- Fixed bleed DoT bars falsely appearing on bleed-immune enemies by requiring player debuff confirmation (`GetUnitAuraInstanceIDs` / `UNIT_AURA`) and cancelling pending bleed casts on Physical `UNIT_COMBAT` `IMMUNE` events (`RMSCombatTimers.lua`).
- Added CurseForge `.pkgmeta` packaging configuration and local `deploy.ps1` / `deploy.bat` scripts.

## 1.5.3 — 2026-11-25
- Fixed empty bar and icon borders remaining visible when ability trackers are inactive.
- Borders now follow displayed bar state for Riposte, Shank and Slice and Dice.
- Combat-timer borders now hide in inactive/unknown states but remain visible in Move / Preview.
- No changes to timer mechanics, positioning, artwork or saved settings.
- In-game verification pending.

# Rogue Mini Suite — Changelog

## 1.5.2 — 2026-11-25

### Icon timers and display
- Refined Riposte, Shank and Slice and Dice icon presentation with square and
  round outlines and improved cooldown-swipe visuals.
- Added icon timer text controls, Center/Below positioning and adjustable font
  size. Improved decimal alignment and natural glyph spacing in icon mode.
- Added consistent physical-pixel outlines around icons in bar layouts and
  adjusted bleed icons to better match their adjacent bar height.

### Pixel alignment and customization
- Improved physical-pixel border alignment for ability, bleed, swing and energy
  bars, including odd sizes and fractional UI scales.
- Improved one-screen-pixel nudging by snapping to the physical-pixel grid
  before applying position changes.
- Added selected-tracker border toggles and individually saved border colors.
- Added selected-tracker text color settings under General.

### Settings and polish
- Reorganized General / Individual bar customization actions.
- Added subtle dividers between setting groups.
- Improved preview icon consistency during movement.
- Updated default settings for new configurations without intentionally
  overwriting existing per-character SavedVariables.

### Known limitations
- Poison Tracker remains disabled and labeled Coming Soon pending client-side
  verification of weapon-poison detection and application.
- Actual timer availability depends on data exposed by the Forever client.
- The complete v1.5.2 release has not been independently verified in-game.

---

## 1.5.1 — 2026-11-25

### Rendering and tracker improvements
- Improved smooth progression across readable-duration ability and bleed bars with a fractional-pixel fill renderer and physical-pixel alignment, based on rendering work developed for Wrack HUD.
- Improved swing fill direction: bars fill towards swing completion in normal or reversed orientation, with the moving edge marker following progress.
- Added configurable bar length and height for Riposte, Shank and Slice and Dice, plus optional moving edge markers.
- Improved combo-point artwork definition and alignment for five non-Shadow Arc styles; original Shadow Arc textures remain unchanged.
- Added optional predicted Rupture (2-second) and Garrote (3-second) tick markers when sufficient aura timing data is available. These are predictions, not observed combat-log ticks.

### Text and configuration
- Added stable fixed-digit timer display to reduce number shifting, with tighter spacing for normal visual appearance.
- Added Left / Center / Right bar text positioning to original ability trackers and bleed timers.
- Bleed text selection now offers mutually exclusive Time, Name or None choices.
- Improved Slice and Dice bar countdown layering and alignment.
- Adjusted the configuration menu's tracker button layout, placement, and padding.

### Known limitations
- Poison Tracker remains disabled and labeled Coming Soon pending live verification of weapon-coating detection and secure application.
- Some in-combat aura durations may be unavailable due to the WoW Forever API; the addon avoids inventing timers where data is not readable.
- Rendering and layout behavior at all UI scales have not been comprehensively verified in-game.

---

## 1.5.0 — 2026-11-25

### New and expanded features
- Unified configuration interface with individual tracker pages, hover help,
  dropdowns, adjustable sliders, and independent tracker customization.
- Additional combo point styles alongside the original Shadow Arc.
- Configurable main-hand and off-hand swing timers with three display layouts,
  adjustable timing visuals, spacing, text and colors.
- Target Rupture and Garrote bleed timers with explicit handling of unavailable
  combat aura duration data.
- Smooth Energy Bar with independent appearance, fill, text, and positioning.
- General positioning grid, selectable tracker positioning and 1-pixel nudges.
- Updated minimap visibility control and tracker move/preview workflows.
- UI fixes for icon placement, slider interaction, selected dropdown highlighting,
  timer text layering and bar geometry during the beta cycle.

### Poison Tracker — Coming Soon
- Poison UI visibly marked Coming Soon and disabled for public release.
- No poison application buttons, poison event monitor, or poison preview enabled.
- Experimental poison source code retained for later testing and development;
  poison application and charge tracking are NOT released or claimed functional.

### Packaging
- Consolidated historical beta notes into this changelog; removed redundant
  release note files from installation package.
- Preserved original tracker logic, texture assets and per-character SavedVariables.

### Verification limitations
- Packaged files and Lua syntax can be checked locally, but gameplay mechanics,
  protected-action behavior and compatibility need client-side testing.

## 1.4.3 — Previous public baseline
- Riposte and Shank alerts, Slice and Dice countdown, Shadow Arc combo point
  display, movable and configurable alert bars/icons, minimap entry point.
