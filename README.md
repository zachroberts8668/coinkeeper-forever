# Coinkeeper Forever

A World of Warcraft addon that tracks your gold per login session: where it came from, where it went, which zones pay best, and how close you are to your goal.

<img src="media/logo.png" width="128" align="right" alt="Coinkeeper Forever logo">

## Install
Install from CurseForge, or download the zip from
[Releases](https://github.com/zachroberts8668/coinkeeper-forever/releases) and extract it so you have
`World of Warcraft\_forever_\Interface\AddOns\CoinkeeperForever\CoinkeeperForever.toc`. Then restart the game.
The same files work in `_classic_era_`, `_classic_` and `_retail_`.

For development, clone this repo and junction it in as `AddOns\CoinkeeperForever`.

If the game lists it as "out of date", run `/dump select(4, GetBuildInfo())` in game and add that number
to the `## Interface:` line of `CoinkeeperForever.toc`.

## Releasing
Add the new version to `CHANGELOG.md`, then push a tag like `v1.0.1`. The GitHub Action
([BigWigsMods/packager](https://github.com/BigWigsMods/packager)) builds the zip, sets the version from the tag,
creates a GitHub release and uploads to CurseForge (needs the `CF_API_KEY` repo secret and
`## X-Curse-Project-ID` in the `.toc`).

## Features
- **Session box**: net gold this session, gold/hour, time played, looted item value, goal progress.
- **Charts** (`/ck`): bar charts by session, day or week (net or gold/hour), with an average line and a moving-average trend line.
- **Sources**: income and spending split into loot, quests, vendor, auction house, mail, trade, repairs, flights, training and more.
- **Looted item value**: priced with TSM or Auctionator if installed, otherwise vendor price.
- **Zones**: which zones earn the most gold per hour.
- **Wealth**: gold across all your characters over time.
- **Savings goal** with progress bar and estimated time to reach it.
- **Milestone alerts** every N gold and when you beat your best session.
- Minimap button, LibDataBroker feed (Titan Panel, ElvUI…), and a settings panel.

## Commands
| Command | What it does |
|---|---|
| `/ck` | Open charts (`/ck sessions`, `days`, `weeks`, `sources`, `zones`, `wealth`) |
| `/ck goal 5000 Swift Gryphon` | Savings goal for this character (`/ck goal 5000 account Mount` counts all characters; `/ck goal clear`) |
| `/ck show`, `/ck hide`, `/ck lock` | Session box |
| `/ck minimap`, `/ck options` | Minimap button, settings |
| `/ck status`, `/ck new`, `/ck reset` | Print session, start a new session, delete this character's history |

## Files
- `CoinkeeperForever.toc`: addon manifest
- `Util.lua`: money/time formatting, categories
- `Core.lua`: saved data, sessions, working out where money came from, loot value, zones, wealth, goals, alerts
- `Display.lua`: session box and shared tooltip
- `Chart.lua`: chart window
- `Minimap.lua`: minimap button and LibDataBroker
- `Options.lua`: settings panel and slash commands
