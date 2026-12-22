# Quest Starter Alert

A World of Warcraft: Forever addon (Interface 16001) that alerts you when you pick up an item that starts a quest.

## Features

- Raid-warning message, sound, chat message and taskbar flash when a quest-starting item lands in your bags.
- A popup showing the item and the quest it starts. Click the icon to start the quest.
- Persistent mode (on by default): the popup stays until you start the quest, the item leaves your bags, or you close it, and it survives `/reload` and relogging. When off, the popup hides after 10 seconds.
- Ignores items already in your bags at login and items whose quest is already in your log or completed.

## Commands

| Command | Effect |
| --- | --- |
| `/qsa` | Show current settings |
| `/qsa toggle` | Turn alerts on or off |
| `/qsa popup` | Turn the popup on or off |
| `/qsa persistent` | Turn persistent popup on or off |
| `/qsa sound` / `screen` / `chat` / `flash` | Turn each part of the alert on or off |
| `/qsa show` | Show the popup for unstarted quest items still in your bags |
| `/qsa reset` | Reset the popup position |
| `/qsa test` | Trigger a sample alert |
| `/qsa scan` | List quest-starting items in your bags |

## Installation

Copy this folder to `World of Warcraft\_forever_\Interface\AddOns\QuestStarterAlert`.

## License

MIT, see [LICENSE](LICENSE).
