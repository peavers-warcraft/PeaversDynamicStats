# PeaversDynamicStats

[![AddonSentry](https://addonsentry.io/api/public/repos/peavers-warcraft/PeaversDynamicStats/badge.svg)](https://addonsentry.io/dashboard/peavers-warcraft/PeaversDynamicStats)

A World of Warcraft addon that visualizes your primary and secondary stats with dynamic bars that update in real-time during combat.

## Features

<!-- peavers:features -->
- Real-time tracking of primary stats (strength, agility, intellect, stamina)
- Real-time tracking of secondary stats (haste, crit, mastery, versatility)
- Tertiary and defensive stats: speed, leech, avoidance, dodge, parry and block
- **HP/s and MP/s bars** (off by default) — current health and mana regeneration per second. MP/s follows the five-second rule on WoW Forever and in-combat regen on retail; HP/s uses the client's Spirit regen where it has one and is measured from your actual health gain elsewhere
- On WoW Forever, the vanilla character sheet's stats in place of mastery, versatility and the tertiary stats: Spirit, attack power, ranged attack power, spell power, bonus healing, hit, spell crit and expertise
- Combat-aware updates with increased frequency during combat
- Customizable bar colors, textures, spacing, and dimensions
- Movable and lockable frame positioning
- Combat-only mode to auto-hide when out of combat
<!-- /peavers:features -->

## Usage

<!-- peavers:usage -->
- `/pds` - Toggle the stats display
- `/pds config` - Open the configuration panel
- Left-click and drag the frame to reposition
<!-- /peavers:usage -->

## Configuration

<!-- peavers:configuration -->
Access settings through `/pds config` to customize:

- Which stats to display (HP/s and MP/s are off until you turn them on)
- Bar colors, size, and spacing
- Frame lock/unlock
- Combat-only visibility
<!-- /peavers:configuration -->


## Installation

### Recommended: PeaversUpdater

Download and install [PeaversUpdater](https://github.com/peavers-warcraft/PeaversUpdater/releases/latest), the desktop updater for the whole Peavers collection. It installs PeaversDynamicStats together with its required dependencies and delivers updates before they reach CurseForge.

### Alternative: CurseForge

1. Download from [CurseForge](https://www.curseforge.com/wow/addons/peaversdynamicstats)
2. Ensure [PeaversCommons](https://www.curseforge.com/wow/addons/peaverscommons) is also installed
3. Ensure [PeaversConfig](https://www.curseforge.com/wow/addons/peaversconfig) is also installed
4. Enable the addon on the character selection screen

---

*Part of the [Peavers](https://peavers.io) addon collection · [Report an issue](https://github.com/peavers-warcraft/PeaversDynamicStats/issues) · [Support development on Patreon](https://www.patreon.com/Peavers)*
