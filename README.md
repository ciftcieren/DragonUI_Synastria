# DragonUI Synastria

A World of Warcraft 3.3.5a addon for the **Synastria** server that fits the server's own UI, and a few
popular Synastria addons, into DragonUI's look.

Everything is switched in DragonUI's settings: **Synastria** tab. `/dsyn` for commands.

## Requirements

- [DragonUI](https://github.com/NeticSoul/DragonUI): this addon builds on it and does nothing without it.

## Features

### Synastria windows

DragonUI frames, buttons, lists, dropdowns and inputs on every server window.

| Character Perks | Lootfilter |
| :---: | :---: |
| ![Character Perks](docs/images/perks.png) | ![Lootfilter](docs/images/lootfilter.png) |

| Resource Bank | Loot Database |
| :---: | :---: |
| ![Resource Bank](docs/images/resource-bank.png) | ![Loot Database](docs/images/loot-database.png) |

| Attuned Items | Attune Bar |
| :---: | :---: |
| ![Attuned Items](docs/images/attuned-items.png) | ![Attune Bar](docs/images/attune-bar.png) |

- Attune Bar on a DragonUI edit-mode mover
- Finder (Tracking) docked to DragonUI's world map, lists in the quest log's frames
- Item Hunt tracker restyle

![Map with the Finder docked](docs/images/map-finder.png)

- Server profession filters inside DragonUI's professions Filter menu

![Profession filters](docs/images/profession-filters.png)

### Character & tracker

- Synastria section in the character stats (movement speed, attunement, prestige)
- Active perks with open tasks in the quest tracker; Perks / Quests / Achievements sections; scrollable tracker
- Quest log opens DragonUI's Map & Quest Log

### Bags and item icons

- Forge letters on item icons (blue T for Titanforged, red W for Warforged, yellow L for Lightforged). Set the corner, font size and windows under Synastria > Forge indicators. Applies to bags, banks, gear, inspect, loot, buyback, trade, mail and auctions when the item link includes forge data.
- Attune bars on items (bags, bank, character panel, guild bank, Bagster), following the server's own settings
- Bagster tabs: Attunable (All / Character / Account) and BoE (All / Attunable)
- Bagster buttons: Deposit materials to the Resource Bank; with ScootsVendor, Sell Scrap runs its auto-sell and
  Never sell / Always sell drop buttons edit its lists

### Synastria extras

- Attune toast in DragonUI's level-up banner style
- All talent specs and multiclass class tabs in DragonUI's talent window
- Stance buttons 11-20 on DragonUI's stance bar, boss frames 5-8 under DragonUI's boss frames
- Detailed terrain fades in as you zoom DragonUI's world map. Adjust the fade and opacity under **Synastria > World map terrain**.

### Optional addon support

Only when the addon is installed:

- ScootsVendor and ScootsCraft windows, ScootsProgressBar bars
- LullehPocketGalaxy uses DragonUI micro-button art and settings window styling. In `/lpg`, assign
  **Pets & Mounts** or **Professions** from the **Micro Menu** action list, or select their icons
  independently under **Micro button art**.
- Questie: its world-map icons drawn on DragonUI's map (zone and continent), click or hover a quest in the Map & Quest Log
  to find its pins; Questie keeps the minimap
- The modified Synastria Questie 9.5.2 also supports routes, the navigation arrow, Shift-click-through, and richer objective tooltips on DragonUI's map.
- Questie-335's map button sits beside the DragonUI filter in windowed mode.
- `_NPCScan.Overlay` draws patrol areas and spawn pins on DragonUI's world map. The legend moves between corners clear of map controls and coordinates. Use the map filter to toggle the overlay. The scanner itself is optional.

## Install

1. Install [DragonUI](https://github.com/NeticSoul/DragonUI).
2. Download this repository (**Code > Download ZIP**) and unzip it.
3. Copy the inner `DragonUI_Synastria` folder (the one with `DragonUI_Synastria.toc` in it) into
   `Interface\AddOns`, next to `DragonUI`.

## Thanks

- [NeticSoul](https://github.com/NeticSoul) for [DragonUI](https://github.com/NeticSoul/DragonUI)
- [Qt](https://github.com/RosemyneH)
- [Scoots](https://github.com/SynScoots)
- [IExpulsion](https://github.com/iExpulsion)
- Lulleh

## License

[MIT](LICENSE)
