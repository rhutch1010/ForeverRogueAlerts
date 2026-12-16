Rogue Mini Suite 1.5.3 — World of Warcraft: Forever
===================================================

INSTALLATION
------------
Extract the ForeverRogueAlerts folder to your World of Warcraft: Forever
Interface/AddOns directory, replacing the previous addon folder.
Do not place the ZIP or an extra nested directory inside AddOns.

Existing per-character settings are kept in ForeverRogueAlertsDB.
This update does not intentionally reset your saved layout or preferences.
Back up the addon folder and SavedVariables before upgrading.

CONFIGURATION
-------------
Type /fra (or /rogueminisuite) to open the unified settings menu.
Individual pages provide tracker options, visual previews, color pickers,
size/scale controls, and positioning settings.

INCLUDED FEATURES
-----------------
- Riposte and Shank alerts: icon, bar, and text modes where available.
- Slice and Dice buff timer: icon or bar and an estimation fallback when needed.
- Multiple combo-point visual styles including Shadow Arc.
- Main-hand and off-hand swing timers with multiple layouts.
- Target Rupture and Garrote bleed timers, with optional predicted tick lines.
- Energy Bar with smooth rendering and customizable visuals.
- General screen grid, exact one-physical-pixel nudging, and selected-tracker
  text and border color options.
- Physical-pixel-aware borders, configurable timer text, radial icon swipes,
  and selected icon round/square presentation.
- Optional minimap button and move/preview tools.

POISON TRACKER — COMING SOON
----------------------------
Poison detection, charge counters, and click-to-apply remain DISABLED in v1.5.3
pending real-client testing. The menu intentionally shows Coming Soon.

FOREVER API LIMITATIONS
-----------------------
Some in-combat aura and cooldown details may be restricted. The addon avoids
claiming exact times when the client does not provide reliable data. Predicted
Rupture and Garrote tick marks are estimates, not observed combat-log ticks.

DIAGNOSTICS
-----------
Developer options can enable swing/bleed diagnostics. /fra diag prints the
latest available report to chat.

RELEASE VERIFICATION
--------------------
ZIP integrity and static checks cannot replace testing in the Forever client.
Report any Lua errors with the exact error message, client build, and steps.
