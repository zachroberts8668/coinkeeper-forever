# CurseForge listing for Coinkeeper Forever

Paste these fields into the "Create project" form on CurseForge.

| Field | Value |
|---|---|
| Game | World of Warcraft |
| Project name | Coinkeeper Forever |
| Summary (one line) | Tracks gold per session: where it came from, where it went, gold per hour, best zones, goals and charts. |
| Main category | Auction & Economy |
| Extra categories | Data Broker, Minimap |
| License | MIT License |
| Logo | `media/logo.png` (512×512) |
| Source / Issues | https://github.com/zachroberts8668/coinkeeper-forever |

## Description

**Coinkeeper Forever** shows how much gold you make each time you play, and where it comes from.

Log in and a small session box starts counting: net gold this session, gold per hour, time played and the value of what you looted. Open `/ck` for charts of every session, day or week, and see which activities and zones really pay.

### Features
- **Session box:** net gold, gold per hour, time played, value of looted items and progress toward your goal.
- **Charts:** bar charts by session, day or week (net gold or gold per hour), with an average line and a trend line.
- **Where your gold went:** income and spending split into loot, quests, vendors, auction house, mail, trade, repairs, flights, training and more.
- **Looted item value:** priced with TSM or Auctionator when installed, otherwise the vendor price.
- **Best zones:** which zones earn you the most gold per hour.
- **Wealth:** gold across all your characters over time.
- **Savings goal:** for one character or your whole account, with a progress bar and an estimate of when you'll reach it.
- **Alerts:** every N gold, and when you beat your best session.
- **Minimap button and LibDataBroker feed** for Titan Panel, ElvUI and other display addons.

### Commands
- `/ck`: open the charts (`/ck sessions`, `days`, `weeks`, `sources`, `zones`, `wealth`)
- `/ck goal 5000 Swift Gryphon`: set a savings goal (`/ck goal 5000 account Mount` counts all your characters; `/ck goal clear` removes it)
- `/ck show`, `/ck hide`, `/ck lock`: the session box
- `/ck minimap`, `/ck options`: minimap button and settings
- `/ck status`, `/ck new`, `/ck reset`: print this session, start a new one, or delete this character's history

### Game versions
Works on **WoW Forever**, Classic Era, Classic and Retail.

Found a bug or have an idea? Open an issue on [GitHub](https://github.com/zachroberts8668/coinkeeper-forever/issues).
