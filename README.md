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

### Signing and the permission

`dev.sh` signs ad-hoc with the hardened runtime by default, so every rebuild asks for Accessibility again. That's the safe choice on a shared or family Mac: no new code inherits the grant silently.

On your own dev Mac you can keep the grant across rebuilds with a self-signed certificate (Keychain Access → Certificate Assistant → Create a Certificate… → Name `Sensei Dev`, Self Signed Root, Code Signing), then `SENSEI_SIGN_IDENTITY="Sensei Dev" ./dev.sh`. Never click "Always Allow" when codesign asks for the key. Anything signed with that cert gets the grant.

**Corporate Macs:** an unnotarized app that watches all keys will likely trip endpoint security. Check with IT before running it.

## Rules

| Rule | What it catches | Teaches | Day-1 mode |
|---|---|---|---|
| menuClick | Clicking a menu item that has a shortcut | that shortcut | Block |
| dockClick | Clicking an app in the Dock | ⌘Tab or ⌘Space | Hint |
| arrowSpam | ← or → five times in a row | ⌥← / ⌘← | Hint |
| deleteSpam | ⌫ five times in a row | ⌥⌫ / ⌘⌫ | Hint |
| wordJumpSpam | ⌥← or ⌥→ five times in a row | ⌘← / ⌘→ | Off |
| browserTab | Clicking a Chrome or Safari tab | ⌘1–9, ⌃Tab | Off |

Change a mode from the menu-bar item. **Hint** shows a toast and lets the action through. **Block** drops it and shows the keys to press instead.

## Tweak it

Everything lives in `~/Library/Application Support/Sensei/` (owner-only permissions):

- `config.json`: modes, thresholds, toast text, exempt apps. **Hot-reloaded within a second**, no rebuild needed. A missing key falls back to its default; out-of-range numbers are clamped; a file edit can't unpause Sensei; a broken file at launch starts it paused.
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
