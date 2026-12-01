# Listing fields

The short fields for each store page, kept here so they stay in step. The long descriptions are [CURSEFORGE.md](CURSEFORGE.md) and [WAGO.md](WAGO.md).

## Name

Store pages (CurseForge and Wago). Search matches names first, so the name carries the words players search for:

```text
Waypoint Tracker - Quest Arrow & NPC Finder (Forever)
```

The in-game addon list, folders and API identifiers stay `Waypoint Tracker` / `WaypointTracker`.

## Summary (CurseForge and Wago)

```text
Find any quest, NPC or item and a 3D arrow takes you there by the fastest route. One-click Nearest: mailbox, repair, flight master, class and profession trainers and more. /way and TomTom-compatible waypoints for WoW Forever.
```

Lead with Find and the arrow by the fastest route (Real routes, on by default), then one-click Nearest for services and trainers. Keep the summary under 250 characters. Refresh the descriptions and their "New in" block with every feature release; keep Treasure hunt (beta) below the main features, with its how-to-enable steps easy to find. For 1.5.0 the new points are: no freeze the first time you search, lighter on your game (about 17% less memory once loaded), and quest chains that follow step by step. They support the lead; they do not replace it. 1.5.1 is a Real routes and Nearest fix release (own-city targets walked to directly, city gates, jumps only when worth it, the arrow saying why); its "New in" block replaces 1.5.0's and the lead stays as is. 1.6.0 adds WoW Forever's own world data (new zones, moved NPCs, Forever quests' givers) and Stop navigating; its "New in" block replaces 1.5.1's, the lead stays, and a Data credits section credits the sources (ForeverDB.net requires its credit line).

## Categories

CurseForge: **Map & Minimap** (main), Quests & Leveling. Chat & Communication was dropped: players browsing it want chat addons.
Wago: Map & Minimap, Quests & Leveling.

## Gallery (available images)

1. `docs/screenshots/01-arrow.jpg`: the arrow in the Barrens (keep first: the arrow in the game world)
2. `docs/screenshots/02-map.jpg`: pins on the Silverpine Forest map
3. `docs/images/feature-grid.png`: features at a glance
4. `docs/images/treasure-hunt.png`: Treasure hunt (beta), illustration
5. `docs/images/colours.png`: the arrow's colours
6. `docs/images/banner.png`: banner

The archived `docs/screenshots/03-window.jpg` shows the old window and was removed from the CurseForge gallery on 2026-11-07.

A real gameplay clip should replace the illustrated `arrow-demo.gif` at the top of the description once recorded: search for an NPC in Find, double-click it, walk while the arrow turns from gold to green, then "You have arrived!" (5 to 10 seconds, about 960 px wide, no chat or other addons on screen). See [capture notes](screenshots/README.md) for future UI images.

## Links

- Website: https://sanjaygbhat.github.io/wowforever-waypoint-tracker/
- Source: https://github.com/sanjaygbhat/wowforever-waypoint-tracker
- Issues: https://github.com/sanjaygbhat/wowforever-waypoint-tracker/issues
- Wiki: https://github.com/sanjaygbhat/wowforever-waypoint-tracker/wiki
- Donation: https://github.com/sponsors/sanjaygbhat

## GitHub repository

About:

```text
WoW Forever addon: find quests, NPCs and items, follow the 3D arrow by the fastest route, and find the nearest services and trainers. /way and TomTom-compatible waypoints.
```

Topics (GitHub allows 20): `world-of-warcraft`, `world-of-warcraft-addon`, `wow`, `wow-addon`, `wowaddon`, `warcraft-addon`, `wow-forever`, `wow-forever-addon`, `classic-plus`, `wow-classic`, `addon`, `waypoint`, `waypoints`, `waypoint-arrow`, `tomtom`, `coordinates`, `navigation`, `quest-helper`, `lua`, `curseforge`.
