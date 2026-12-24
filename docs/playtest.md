# Playtesting the demo

## Run it
- Windows: `build/demo/card-shop-demake.exe`. This is a debug build, so
  errors carry script line numbers. Start the `console.exe` next to it
  instead if you want to watch the log.
- Rebuild it from a checkout:
  `godot --headless --path engine --export-debug "Windows Desktop" ../build/demo/card-shop-demake.exe`
  (see native/README.md for the extension).

## First launch
- **Import your dumps:** title screen, then **Import game data** (or drop
  the file on the window). Import both EDS and WC2006 for the full card
  pool, about 2,200 cards. Imported data stays on your machine.
- **How to play** on the title screen covers the controls and the basic
  loop. It also opens once when you start a new shop.

## Keys
| Key | Does |
|---|---|
| WASD / arrows | move, pick in menus |
| Space / Enter (or Z) | A: use, talk, confirm |
| Shift / Esc (or X) | B: back, cancel |
| Tab | Start: duel phase menu |
| E (hold) | R: fast time |
| Q (hold) | L: bigger price steps |
| **F9** | bug report |
| **F10** | debug panel |

## Reporting
**F9** works anywhere, even mid-duel. Type what happened and what you
expected, then press Ctrl+Enter to send.

Each report saves:
- a screenshot
- your save at that moment
- where you were (menu, duel turn, duel log)
- recent errors

Reports stay on this computer. Claude checks them at the start of every
session (`python tools/dev/reports.py`), so just say "check reports".
Small things count too: confusing text, prices that feel wrong, a dull
stretch, anything you wished you could do.

## Debug panel
**F10** pauses the game and opens a list of tools:
- **Money and reputation:** add cash, raise or lower reputation.
- **Time:** change the game speed, skip to closing, skip 1, 7 or 30 days.
  Skipping pays rent and moves the market.
- **Customers:** make a customer or a regular walk in, or put a seller or a
  trader at the register.
- **Stock:** get a free box of the newest set, stock every shelf, open
  packs into the singles case.
- **Duels:** start a practice duel, or win or lose the current one.
- **Saves:** two save slots, so you can try something risky and restore.
- **Diagnostics:** the error log, plus the build, FPS and error count in
  the header.

## Good things to try
- Play the first week straight: stock, price, ring up customers, order.
- Challenge a few customers to duels, then play a locals night.
- Skip ahead a few months with F10 and see whether the shop still makes
  sense: new sets, prices, the local meta, regulars.
