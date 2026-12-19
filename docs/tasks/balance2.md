# Task: balance2 — continue balancing (bot already exists)

Files you own: `scripts/world/debug_bot.gd`, `data/organs.json` (VALUES only), `data/enemies.json`
(values), `data/waves.json`, `docs/balance_report.md`.
First read `docs/tasks/balance.md` (the original goals), then `scripts/world/debug_bot.gd`.

Run the bot (takes ~1-2 minutes):
`& "C:\Users\Пользователь\tools\godot\Godot_v4.7.2-stable_win64_console.exe" --headless --path . --fixed-fps 20 -- --bot --frames=40000 --report`
It prints `BOT t=.. wave=..` lines, `BOT_RESULT`, and `HEART_DMG {caller: damage}` (who damaged the heart).

## Current state (lead's findings)
- A bug where enemies hit the heart from across the map is FIXED. The bot now dies at wave 8:
  glucose reaches 0 around wave 7-8, O2 drops to 0.35, toxins ~57, then starvation (8 hp/s) kills the
  heart. Meanwhile the bot sits on 400+ unspent biomass.
- So the BOT is too passive in the economy: fix the bot first —
  * re-evaluate every 2 s: if glucose income − upkeep < +0.5/s or glucose < 80 → build another gut on
    the best remaining nutrient bed (prefer placements covering 3-4 nutrient cells with nutrient > 0;
    guts on depleted beds are useless — remove them with `sim.remove_at` to recover biomass);
  * if `sim.oxygen < 0.9` → another lung; if `sim.toxin_rate > 0` and toxins > 25 → another liver;
  * keep defense scaling with the wave number (one more turret per wave, alternate mast cell /
    antibody gland, placed on the enemies' approach between breach and heart);
  * rebuild destroyed organs.
- Then tune numbers so that: a good bot wins or reaches wave 15+; `--bot=idle` (build nothing) dies
  before wave 6; nutrient beds deplete slowly enough that a player needs to expand 2-3 times per game.
- Write `docs/balance_report.md`: iterations table (change → wave reached, heart hp, time) and
  suggestions for code constants you cannot change.
Do not edit any file outside your list. Final answer: final bot result + key value changes.
