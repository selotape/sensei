# Sensei design

Full design doc: https://claude.ai/artifact/JJwHwdTFKMWmfeXJsMUnwJ

## Shape

```
macOS keys + clicks ─▶ EventTap ─(click point)─▶ AXProbe ─(Target)─┐
                          │  ▲                                     │
                    Input ▼  │ Outcome (drop or pass)              │
                         Judge (SenseiCore) ◀───────────────────────┘
                          │
                          ├─▶ Toast       (the lesson on screen)
                          ├─▶ StatusBar   (✓obeyed ✗slow, modes, pause)
                          └─▶ Store       (config.json, log.jsonl, feedback.jsonl)
```

- **SenseiCore** holds every decision and imports only Foundation. Time and the frontmost app are passed in, so it's deterministic and fully covered by `SenseiCheck`.
- **Sensei** is the thin macOS layer: an active `CGEventTap` at the session level, the Accessibility API to identify what was clicked (and read a menu item's shortcut from `kAXMenuItemCmd*`), plus an `NSPanel` toast and an `NSStatusItem`.

## How the Judge decides (in order)

1. ⌃⌥⌘S toggles pause and ⌃⌥⌘X writes feedback. Both are swallowed, and both work even while paused.
2. When paused, or when the app is in `exemptBundleIds`, everything is allowed.
3. On a new local day, the score resets.
4. If a lesson is pending and this press is one of its `expect` shortcuts within `obeyWindow`, it counts as obeyed.
5. Update the streak (same key and mods, each within `spamGap`). Any other key or a click resets it.
6. Run the rules in order, and the first hit wins. Its mode decides Hint or Block. The first hit is logged and scored, and later presses in a blocked streak are blocked silently.
7. Circuit breaker: more than `breakerBlocks` blocks within `breakerWindow` seconds pauses Sensei.

## Things only a real Mac can confirm

- The AX glyph and modifier values in `KeyNames.swift`.
- Whether a dropped mouse-down on an open menu item stops the action (the design assumes yes, because the tap sits before the app).
- Chrome's tab role and subrole (`AXRadioButton` / `AXTabButton`). Use ⌃⌥⌘X on a tab click to see the real values.
