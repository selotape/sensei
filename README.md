# Sensei 🥋

A macOS menu-bar app that makes the slow way fail. Click a menu item that has a shortcut, and Sensei blocks the click and shows the keys. Tap ← five times, and it suggests ⌥←. You learn the Mac keyboard on real work, not in drills.

## Run it

```bash
git clone https://github.com/selotape/sensei && cd sensei
./dev.sh          # self-test, build, sign, launch
```

Gentle start (hints only, nothing blocked): `./dev.sh soft`. Quit from the menu-bar item → Quit Sensei. Remove everything: `./uninstall.sh`.

The first launch asks for **Accessibility** (System Settings → Privacy & Security → Accessibility → Sensei on). If the menu bar says `tap failed`, also turn on **Input Monitoring** for Sensei.

**Panic key: ⌃⌥⌘S** pauses and resumes everything. If more than 20 blocks fire in a minute, Sensei also pauses itself.

### Keep the permission across rebuilds (one-time)

macOS ties the Accessibility grant to the app's signature, and an ad-hoc signature changes on every build. Make one self-signed certificate and `dev.sh` will use it:

Keychain Access → Certificate Assistant → Create a Certificate… → Name `Sensei Dev`, Identity Type *Self Signed Root*, Certificate Type *Code Signing* → Create.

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

Everything lives in `~/Library/Application Support/Sensei/`:

- `config.json`: modes, thresholds, toast text, exempt apps. **Hot-reloaded within a second**, no rebuild needed. A missing key falls back to its default.
- `log.jsonl`: one line per slow-way action or obeyed lesson. It never holds typed text.
- `feedback.jsonl`: press **⌃⌥⌘X** right after Sensei gets something wrong. The line records what it saw (the clicked element's role and title, the last few key names, the verdict).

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
