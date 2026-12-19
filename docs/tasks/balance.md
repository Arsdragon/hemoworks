# Task: balance — autoplay bot + tuning the numbers

Files you own: `scripts/world/debug_bot.gd` (new), `data/organs.json` (VALUES only — never rename or
remove keys), `data/enemies.json` (values), `data/waves.json`, `docs/balance_report.md` (new).
Read AGENTS.md, sim.gd, vessel_network.gd, blood_infection.gd, organ.gd, map_gen.gd,
enemy_manager.gd, wave_manager.gd, defense_system.gd, debug_shot.gd (see the `--bot` hook) and all data/*.json.

## 1. Bot (scripts/world/debug_bot.gd, extends Node, `func setup(world, args: Dictionary)`)
Plays a campaign like a decent new player, using ONLY the public Sim build API
(`can_place_organ`, `place_organ`, `place_vessel`, `set_bpm`, ...). In `setup`: set
`Game.settings["tutorial_done"] = true` in memory only (do NOT call Game.set_setting / save), and if
`world.tutorial` exists call `queue_free()` on it. Set `world.sim.speed = 3`.
Strategy (runs every 2 game seconds): keep a priority list — connect a lung, a gut on the nearest
nutrient bed (route an L-shaped vessel from the heart's border or from the nearest connected vessel
cell; you may reuse `DebugShot.route`-style logic but write your own in your file), a second gut, a
liver when toxins > 20, then defense: mast cells + antibody glands placed between each breach
(`sim.grid.breaches`) and the heart (around 6-10 cells from the heart toward the breach), connected by
vessels, plus a few membranes; a lymph node on the main trunk after wave 4; upgrade the busiest
vessel cells to arteries when `network.max_stress > 0.9`; raise bpm to 95 when perfusion < 0.9.
Spend biomass greedily but keep 40 in reserve. Spend genes on mutations when available (cheapest first).
Every wave start and at the end print one line:
`BOT t=.. wave=.. biomass=.. glucose=.. O2=.. tox=.. perf=.. organs=.. enemies=.. heart_hp=..`.
Print `BOT_RESULT victory|defeat wave=N t=T` on `sim.game_over`.
Run (headless, fixed timestep so it runs much faster than real time):
`& "<godot console>" --headless --path . --fixed-fps 20 -- --bot --frames=40000`

## 2. Tuning goals (edit the JSON values, re-run the bot, iterate)
- Opening: with the bot's build order, glucose must not hit 0 in the first 5 minutes and biomass
  income should allow the first defense before wave 1 (150 s).
- A competent bot should survive at least to wave 12 and ideally win; a do-nothing run (bot with
  `--bot=idle` that builds nothing) must lose before wave 6. If the bot wins too easily (heart > 80% HP
  at the end), increase difficulty in waves 12-20.
- Phages must matter: by wave 8 infection via vessels should cause at least one infected organ
  for the bot without a lymph node (check by temporarily disabling the lymph step).
- Vessel overload must happen in normal play (single long vessel lines with 4+ organs should strain).
- Keep the numbers human-readable (round values).
## 3. docs/balance_report.md
Before/after table of the changed values, bot results per iteration (wave reached, time, heart hp),
and any problems that need CODE changes (constants inside sim.gd like starvation damage, toxin
damage, creep diffusion) listed as suggestions — do not edit code files you don't own.
Final answer: summary of the final bot result and the key changes.
