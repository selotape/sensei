# Sensei 🥋

A macOS menu-bar app that makes the slow way fail. Click a menu item that has a shortcut, and Sensei blocks the click and shows the keys. Tap ← five times, and it suggests ⌥←. You learn the Mac keyboard on real work, not in drills.

## Run it

```bash
git clone https://github.com/selotape/sensei && cd sensei
./dev.sh          # self-test, build, sign, launch
```

Gentle start (hints only, nothing blocked): `./dev.sh soft`. Something wrong? `./report.sh` copies a debug report to the clipboard. Quit from the menu-bar item → Quit Sensei. Remove everything: `./uninstall.sh`.

The first launch asks for **Accessibility** (System Settings → Privacy & Security → Accessibility → Sensei on). If the menu bar says `tap failed`, also turn on **Input Monitoring** for Sensei.

**Panic key: ⌃⌥⌘S** pauses and resumes everything. If more than 20 blocks fire in a minute, Sensei also pauses itself.

**Learning loop** (ideas from Key Promoter X):
- **Mute:** every hint has a "Don't remind me" button (the 🥋 menu also has "Mute “⌘N”"), and the menu's Muted list undoes it.
- **Graduation:** use a shortcut 10 times in a row (`graduateAfter`) and Sensei stops teaching it. 🎓
- **Escalation:** miss the same menu shortcut 5 times in a row (`escalateAfter`) and its hint becomes a block until you use it once. Off when the key is missing from config.json, and off in the soft preset.
- **Stats…** in the menu opens a page with per-shortcut progress and the last 14 days.

**Rules of thumb Sensei follows:** key-spam hints only fire while you type in a text field (never for arrows in a video, list or spreadsheet), and never block in a terminal (vim and tmux use ⌃ keys). After a hint the click already happened, so the hint says "next time" rather than asking you to press it again. Holding a key, or tapping it again and again, counts as one use. "Give it a shortcut?" only appears for items in an app's menu bar.

**Menu key: ⌃⌥⌘M** opens the Sensei menu at the mouse (handy when the menu-bar icon hides behind the notch). It shows your most-missed shortcuts. Each toast says how many times you have missed that shortcut, and a menu item with no shortcut clicked 3 times gets a "Give it a shortcut?" suggestion.

### Auto-update

`./autoupdate.sh on` checks every 5 minutes. When main has a new commit whose CI passed, it pulls it and reinstalls (`./dev.sh`, so your config is kept). It skips the update if you have local edits. `./autoupdate.sh off` stops it, `./autoupdate.sh now` checks right away, and its log is `autoupdate.log` in the Sensei folder.

### Signing and the permission

The first `./dev.sh` creates a local code-signing identity, "Sensei Signing", in its own keychain (`scripts/make-signing-cert.sh`; the keychain's random password sits in an owner-only file). Every build is signed with it, with no dialog, so auto-updates work in the background and macOS treats each rebuild as the same app: you allow Accessibility once. A build that fails to sign never replaces the installed app. If Sensei ever loses the permission, it says so on screen every 15 minutes. Builds use the hardened runtime, so nothing can inject code into the app that holds the permission.

Trade-off: anything signed with that identity and Sensei's bundle id inherits the permission. Only build from this repo. `./uninstall.sh` tells you how to remove the identity.

**Corporate Macs:** an unnotarized app that watches all keys will likely trip endpoint security. Check with IT before running it.

## Rules

| Rule | What it catches | Teaches | Day-1 mode |
|---|---|---|---|
| menuClick | Clicking a menu item that has a shortcut | that shortcut | Block |
| dockClick | Clicking an app in the Dock | ⌘Tab or ⌘Space | Hint |
| arrowSpam | ← or → five times in a row, while typing in a text field | ⌥← / ⌥→ | Hint |
| deleteSpam | ⌫ nine times in a row (`deleteThreshold`), in a text field | ⌥⌫ | Hint |
| wordJumpSpam | ⌥← or ⌥→ five times in a row, in a text field | ⌘← / ⌘→ | Off |
| browserTab | Clicking a Chrome or Safari tab | ⌘1–9, ⌃Tab | Off |

Change a mode from the menu-bar item. **Hint** shows a toast and lets the action through. **Block** drops it and shows the keys to press instead.

## Tweak it

Everything lives in `~/Library/Application Support/Sensei/` (owner-only permissions):

- `config.json`: modes, thresholds, toast text, exempt apps. **Hot-reloaded within a second**, no rebuild needed. A missing key falls back to its default; out-of-range numbers are clamped; a file edit can't unpause Sensei; a broken file at launch starts it paused.
- Menu titles are read only to show them on the toast and to count clicks on items with no shortcut (after 3, Sensei suggests giving it one). The counts live in memory only.
- `log.jsonl`: one line per slow-way action or obeyed lesson: rule, mode, shortcut, time. No typed text and no window, tab or menu titles. Rotates at 2 MB.
- `feedback.jsonl`: press **⌃⌥⌘X** right after Sensei gets something wrong. The line records what it saw: the clicked element's role and app id, the last few ⌘-shortcuts or navigation keys, the verdict. No titles, no typed text.

```json
{
  "modes": { "dockClick": "block", "browserTab": "hint" },
  "spamThreshold": 5,
  "spamGap": 0.6,
  "obeyWindow": 10,
  "toastSeconds": 2.5,
  "exemptBundleIds": ["us.zoom.xos"],
  "texts": { "menuClick": { "detail": "Keys, not clicks" } },
  "breakerBlocks": 20,
  "breakerWindow": 60
}
```

## For the coding agent

- `swift run SenseiCheck` must pass before every relaunch, and CI runs it on macOS for every push.
- A feedback fix starts from the newest `feedback.jsonl` line, adds a SenseiCheck case that reproduces it, then fixes it.
- Keep the tap callback fast: decode, judge, return. File writes go on the Store's queue, and UI goes through `DispatchQueue.main.async`.
- Never log or store typed characters.

See [DESIGN.md](DESIGN.md) for how it works.
