# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## Summary

- [Changelog](#changelog)
  - [Summary](#summary)
  - [Template](#template)
  - [\[0.0.2\] - 2026-12-16](#002---2026-12-16)
    - [Added in 0.0.2](#added-in-002)
    - [Changed in 0.0.2](#changed-in-002)
    - [Fixed in 0.0.2](#fixed-in-002)
    - [Removed in 0.0.2](#removed-in-002)
    - [Known limitations in 0.0.2](#known-limitations-in-002)
  - [\[0.0.1\] - 2026-12-16](#001---2026-12-16)
    - [Added in 0.0.1](#added-in-001)

---

## Template

```md
## [x.y.z] - aaaa-mm-jj - TITLE

### Added in x.y.z

- <what has been added>

### Changed in x.y.z

- <what has been changed>
```

These are the _minimum_ categories but you are free to add more subsections

---

## [0.0.2] - 2026-12-16

### Added in 0.0.2

- Optional, replayable tutorial covering combat and equipment, without affecting saves, statistics, or unlocks.
- Creative mode with configurable dungeon, hero, enemy, bestiary, and personality settings. Creative adventures are labeled and excluded from normal statistics and unlocks.
- Character, personality, and starting artifact unlocks earned through normal play. Reaching room 30 in two distinct adventures with the previous choice unlocks the next one.
- Alchemist, Archer, and Necromancer classes, with healing, ranged damage, and temporary enemy resurrection abilities respectively.
- Self-hosted online multiplayer for two to four players, with private invitation codes, matchmaking by progress, server-controlled combat, shared loot, and reconnection after a pause.
- Separate multiplayer accounts, achievements, unlocks, and statistics.
- Persistent, separate solo and multiplayer gold wallets. Defeated enemies drop gold, which is earned on clearing the room; multiplayer gold is shared among the group.
- Item resale from the bag in cleared rooms, at the item's full value. Gold is disabled in Creative mode and the tutorial.
- Inventory sorting and item comparisons with color-coded stat differences, including comparisons against compatible equipped items.
- Fullscreen mode, window resolution, texture filtering, and visual effect options, including 3440 × 1440 ultrawide support.
- Application icon for the Windows executable.

### Changed in 0.0.2

- Replaced the separate local player and admin profiles with one renameable profile; existing local saves remain accessible.
- Adjusted room scaling so enemy health and damage increase with progression, while individual encounters remain random.
- Improved inventory navigation: **À équiper** is the default filter, and the last filter and sort order are retained during the session.
- Added class-specific equipment slots, direct exchanges between compatible equipped slots, and live equipment previews before confirming a change.
- Added item icons to the room loot chest and select the chosen item when opening the inventory.
- Extended backgrounds and interface elements across ultrawide displays.
- Expanded automated tests and added an optional local multiplayer verification.

### Fixed in 0.0.2

- Defeated enemies no longer act before disappearing.
- Applied display, text, accessibility, and audio settings correctly.
- Displayed positive item-comparison differences in green.
- Made the cooperative gold and resale test independent of the randomly generated enemy count.

### Removed in 0.0.2

- Removed the main-menu help button, the enemy selection border, and the persistent save confirmation text.

### Known limitations in 0.0.2

- Multiplayer traffic is unencrypted; passwords and game data can be intercepted or modified in transit.
- Active multiplayer games exist only in server memory and are lost if the server stops or restarts.
- Gold cannot yet be spent in a shop. The Alchemist's potion currently heals only its own hero.

---

## [0.0.1] - 2026-12-16

### Added in 0.0.1

Convert the initial project from C# to Godot