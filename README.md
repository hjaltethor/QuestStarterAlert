# Quest Starter Alert

A World of Warcraft: Forever addon (Interface 16001) that alerts you when you pick up an item that starts a quest.

## Features

- A popup showing the item and the quest it starts. Click the icon to start the quest.
- A sound, chat message and taskbar flash when the item lands in your bags. A raid-warning message is shown instead of the popup while you're in combat or when the popup is turned off.
- Persistent mode (on by default): the popup stays until you start the quest, the item leaves your bags, or you close it, and it survives `/reload` and relogging. When off, the popup hides after a set time (10 seconds by default).
- Ignores items already in your bags at login and items whose quest is already in your log or completed.

## Settings

Open the settings with `/qsa`, or from **Options > AddOns > Quest Starter Alert**. You can turn each part of the alert on or off, choose whether the popup stays until handled or how long it stays up, and test the alert.

## Commands

| Command | Effect |
| --- | --- |
| `/qsa` | Open the settings |
| `/qsa help` | Show current settings and the list of commands |
| `/qsa toggle` | Turn alerts on or off |
| `/qsa popup` | Turn the popup on or off |
| `/qsa persistent` | Turn persistent popup on or off |
| `/qsa sound` / `chat` / `flash` | Turn each part of the alert on or off |
| `/qsa show` | Show the popup for unstarted quest items still in your bags |
| `/qsa reset` | Reset the popup position |
| `/qsa test` | Trigger a sample alert |
| `/qsa scan` | List quest-starting items in your bags |

## Installation

Copy this folder to `World of Warcraft\_forever_\Interface\AddOns\QuestStarterAlert`.

## License

MIT, see [LICENSE](LICENSE).
