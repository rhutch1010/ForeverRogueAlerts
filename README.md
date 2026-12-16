# RogueSuiteLite (Rogue Mini Suite)

**RogueSuiteLite** (`ForeverRogueAlerts`) is a lightweight, pixel-aligned Rogue combat HUD built for **World of Warcraft: Forever** (`Interface: 16001`).

## Features

- **Ability & Buff Trackers:** Riposte, Shank, and Slice and Dice timers with icon, bar, and text presentation modes, cooldown swipes, and customizable borders/colors.
- **Combo Points:** Shadow Arc plus five additional styles (daggers, gems, pips, runes, and segments).
- **Smooth Energy Bar:** Independent energy bar with customizable size, scale, fill, text, borders, and positioning.
- **Main-Hand & Off-Hand Swing Timers:** Native WoW Forever swing event tracking with three layout styles, normal or reversed fill direction, and moving edge markers.
- **Target Bleed Timers (Rupture & Garrote):** Tracks all ranks with secret-safe Forever combat aura handling, bleed-immunity filtering, and optional predicted tick lines (2s Rupture / 3s Garrote).
- **Pixel-Crisp Customization:** Unified settings menu via `/fra` or `/rogueminisuite` (plus optional minimap button), Move/Preview mode, alignment grid, and 1-physical-pixel nudging.

## Local Deploy & Packaging

- Deploy to WoW Forever AddOns: `.\deploy.ps1` (or double-click `deploy.bat`)
- Build CurseForge-ready archive: `.\deploy.ps1 -Package`

## Notes

- **CurseForge Project ID:** `1878794`
- **Saved Settings:** Per-character settings are stored in `ForeverRogueAlertsDB`.
- **Poison Tracker:** Currently marked **Coming Soon** and disabled pending full in-game verification.
