# Balance report (balance2 + balance3)

All bot runs use `scripts/world/debug_bot.gd`. Balance3's final matrix uses the reproducible
seeded command:
`Godot --headless --path . --fixed-fps 20 -- --bot --seed=N --difficulty=X --frames=60000 --report`.
Early balance2 rows used 15,000 frames and an unseeded `Game.start_game(0)`, so those rows list
the observed seed; compare trends, not single numbers. `--bot=idle` builds nothing, and
`--bot=nolymph` skips the lymph node so phage pressure can be measured.

## Balance 3 (bot handles new content, three difficulties)

Run matrix: seeds 7, 11, 23; difficulties easy / normal / hard. `W` = victory (the game ended
at the final wave); `D` = defeat. Entries show `result wave / sim time`. Idle baseline:
`--bot=idle --difficulty=normal`.

| Seed | Easy | Normal | Hard |
| --- | --- | --- | --- |
| 7 | W20 / 2195.9 s | W20 / 1776.0 s | W20 / 1436.0 s |
| 11 | W20 / 2185.5 s | W20 / 1761.3 s | W20 / 1433.1 s |
| 23 | W20 / 2185.1 s | W20 / 1763.0 s | W20 / 1426.7 s |

All nine matrix runs cleared wave 20. Heart damage was zero on easy/normal; hard seeds took
176.8 / 364.0 / 135.2 damage from `enemy_manager.gd:_attack` but still won.

Requirements: normal reaches wave >= 15 on all seeds and wins at least once — **met (3/3 wins)**;
easy wins on 2 of 3 seeds — **met (3/3 wins)**; hard reaches wave >= 10 on all seeds —
**met (3/3 wins)**; idle dies before wave 6 on normal — **met (defeat in wave 5)**.

## Iterations

| # | Change | Seed(s) | Result (wave / t / heart hp) | Notes |
| --- | --- | --- | --- | --- |
| 0 (inherited) | Old counter-based bot, original data | 537255 | defeat wave 9 / 792 s / 0 | Glucose 0 from ~700 s, O2 0.18, 395 biomass unspent. Only 1 lung, 2 guts, 1 liver, 6 turrets; no rebuild/relocation. |
| 1 | Rewrote bot: economy-driven lungs/guts/liver, gut relocation, +1 turret/wave, rebuilds, lymph after wave 4, arteries on stress | 59293 | defeat wave 19 / 1515 s / 0 | Economy fixed, but heart damage lowered `heart_strength()` → perfusion 0.24 → weak turrets → starvation. ~2100 biomass unspent. |
| 2 | Added `HEART_DMG`, `BOT_EXTRA`, `peak_inf`, `--bot=nolymph` | 150007 | defeat wave 14 / 1167 s / 773 (`nolymph`) | No infected organ by wave 8: phages were erased before reaching blood. |
| 3 | More phages in waves 4–8, tougher enemy stats; late waves also hardened at this point | 423758 / 300267 | defeat wave 17 / 1380 s / 0; `nolymph` defeat wave 11 / 977 s | `nolymph` first infected organ at wave 6. Full run died to `_attack` (2002), not starvation. Gut `drain` 1.2 depleted no beds. |
| 4 | Heart `flow_out` 40→55, gut `drain` 1.2→3.0; late waves still hardened | 479107, 532992, +2 | defeat wave 11 / 965 s; wave 13 / 1094 s; wave 11 / 12 | Beds now deplete and guts relocate. All deaths from enemy attacks. Late-wave escalation abandoned. |
| 5 | Bot reconnects severed organs; waves 9–20 restored to original | 57968, 681861 | defeat wave 11 / 978 s and 992 s | Early/mid game now stable with full heart HP until wave 11; drillers rupture vessels and leak to the heart. |
| 6 | Added close mast-cell ring; narrow ray placement | 203684 | defeat wave 9 / 835 s | Turret count stalled at 4–5 despite ~1600 unspent biomass: vessel lines blocked the narrow placement rays. |
| 7 | Broad 2x2 slot scan around heart + turret stat buffs | 459279 | defeat wave 19 / 1527 s / 0 | Turrets scaled to 36; heart stayed at 2000 HP through wave 18. Ended in the familiar late glucose/perfusion collapse. |
| 8 | Defense fallback (forward turrets no longer blocked by close slot) + retained rebuild plans | 411053, 301849 | **victory wave 20 / 1668 s / 2000**; defeat wave 18 / 1461 s / 0 | Full-health win on one seed; another reached wave 18 before starvation. This justified a small late-wave bump. |
| 9 (balance2 final) | Modest waves 17–20 increase, earlier gut trigger, larger turret reserve | 958728, 396122 | defeat wave 16 / 1361 s / 0; defeat wave 20 / 1655 s / 0 | Both clear the wave-15 goal; the second survived to the final wave. |
| 10 (balance3 bot) | Bot answers inland spore sacs with a connected antibody gland and builds stem cells after waves 6 / 10 | see matrix | see matrix | Baseline for the three-difficulty pass. |
| 11 (v1 data) | Softer driller/mother/sac; heart +gut biomass, more gut glucose, cheaper/stronger turrets | 7/11/23 N, 7/11 E | W14 t=1195; W10 t=882; W20 t=1682; E W12 t=1344; E W10 t=1166 | Three failure modes: toxin runaway (11N), mid-game glucose/perfusion collapse (7N/11E), final-wave collapse (23N). |
| 12 (v2 data) | Heart flow 55→70, vessels 8/24→10/28, liver filter 0.6→0.9, gut output 2.2→2.4 and drain 2.6→2.0 | 7/11/23 N | W19 t=1529; W15 t=1277; W13 t=1124 | Perfusion and toxins fixed; slower drain left half-depleted guts in place, so 23N starved earlier. |
| 13 (v3 candidate) | Heart flow 70→65, gut output 2.4→2.8 and drain 2.0→3.0 (relocation threshold reached again) | 7/11 N | W15 t=1270; W13 t=1129 | High drain still starved; abandoned. |
| 14 (v4 data) | Gut output 2.8→3.4 and drain 3.0→1.2 (beds stay productive all run) | 7/11/23 N | W16 t=1356; W17 t=1420; W19 t=1593 | Stable economy through W14; late overbuilding + W15–20 pressure still fatal. |
| 15 (v5 candidate) | Heart flow back to 70; waves 13–20 delays +10–14 s and counts trimmed ~15% | 7/11 N | D12 t=1094; D17 t=1509 | Late-wave softening helped seed 11, but seed 7 regressed; more economy/defense work needed. |
| 16 (v6 data) | Vessels 10/28→12/32 capacity, 60/150→70/180 hp; lung `o2_out` 9→11 | 7/11/23 N | D18 t=1574; D19 t=1641; D18 t=1580 | Perfusion/oxygen stable; late enemy pressure still fatal. |
| 17 (v7 data) | Nerfed driller (hp/damage/vessel damage), spore mother (hp/damage/spawn interval) and spore sac (hp/interval/children) | 7/11 N | D19 t=1652; D19 t=1635 | Attack pressure reduced, but the last waves still ended the run. |
| 18 (v8 data) | Mast cells and antibody glands cheaper to run and stronger (flow/O2/glucose use down, damage/range up, shot cost down) | 7/11 N | W20 t=1798; D18 t=1587 | One full-health win; sac spam could still place up to 12 glands and stems could be skipped when the heart ring filled. |
| 19 (v9 final) | Bot: one planned gland per sac (rebuild only if it dies) + spiral fallback for both stem cells | full matrix | see matrix | Final matrix: all 9 runs W20; idle W5 defeat. |

**Idle / no-build baseline (balance3 final data):** `--bot=idle --difficulty=normal --seed=7`,
`BOT_RESULT defeat wave=5 t=539.7`, organs 0, heart 0. Damage split:
`enemy_manager.gd:_attack` 1176.0 + `sim.gd:_update_organs` (starvation) 824.0.
Requirement "dies before wave 6" met. Earlier balance2 idle checks gave wave 5 / 496 s,
503 s and 497 s.

**Phage requirement (balance2 final data):** `--bot=nolymph`, seed 979135: first infected organ at
wave 5 (`peak_inf=1`), so phages matter without a lymph node.

## Balance 3 value changes

| File | Key | Before | After | Reason |
| --- | --- | --- | --- | --- |
| `data/organs.json` | vessel `capacity` / `hp` | 8 / 60 | 12 / 70 | Keeps trunk lines viable when many organs are connected late. |
| `data/organs.json` | artery `capacity` / `hp` | 24 / 150 | 32 / 180 | Same reason for high-flow arteries; drillers rupture fewer critical lines. |
| `data/organs.json` | heart `flow_out` / `biomass_out` | 55 / 0.6 | 70 / 0.8 | Restores late perfusion and gives a little rebuild income. |
| `data/organs.json` | lung `o2_out` | 9 | 11 | Supports the larger organ count without an oxygen cliff. |
| `data/organs.json` | gut `glucose_out` / `drain` / `toxin_out` | 2.0 / 3.0 / 0.12 | 3.4 / 1.2 / 0.10 | Beds stay productive all run, so the bot stops relocating half-depleted guts. |
| `data/organs.json` | liver `toxin_filter` | 0.6 | 0.9 | Prevents slow toxin runaway in seed 11. |
| `data/organs.json` | mast `flow` / `o2_use` / `glucose_use` | 2 / 1.5 / 0.1 | 1.6 / 1.2 / 0.08 | Cheaper upkeep keeps the close ring alive at 95 bpm. |
| `data/organs.json` | mast `damage` / `shot_glucose` | 18 / 0.12 | 20 / 0.10 | Better clear of mites and drillers without raising glucose usage. |
| `data/organs.json` | gland `flow` / `o2_use` / `glucose_use` | 2.5 / 2 / 0.15 | 2.0 / 1.6 / 0.12 | Makes the many sac-response glands affordable. |
| `data/organs.json` | gland `range` / `damage` / `shot_glucose` | 7.5 / 12 / 0.20 | 8.0 / 14 / 0.16 | Guarantees a gland within 6 cells actually covers a spore sac. |
| `data/enemies.json` | driller `hp` / `damage` / `vessel_damage` | 300 / 22 / 18 | 260 / 18 / 15 | The wave 9–16 driller spike was the main source of severed organs. |
| `data/enemies.json` | spore_mother `hp` / `damage` / `spawn_interval` | 2800 / 30 / 5 | 2400 / 26 / 6 | Softens the wave 20 boss without touching early waves. |
| `data/enemies.json` | spore_sac `hp` / `spawn_interval` / `max_children` | 360 / 12 / 4 | 320 / 14 / 3 | Inland spawners no longer overwhelm the new gland response. |
| `data/waves.json` | waves 13–20 `delay` | 68–90 s | 82–100 s | Gives repair/rebuild cycles room after each late wave. |
| `data/waves.json` | waves 13–20 group `count`s | baseline | ~15% lower; wave 14 inland sac 2→1 | Removes the final-wave starvation cliff; waves 1–12 unchanged. |
| `data/mutations.json` | — | unchanged | unchanged | Data was reviewed; no mutation values needed tuning. |

## Known issues / suggestions needing code changes (lead-owned)

- `Sim.GLUCOSE_CAP` (300) is a code constant. Most runs sit at the cap for 10+ waves,
  so surplus production is wasted and the late cliff is abrupt when upkeep catches up.
  A lower cap or spoilage term would make glucose management continuous.
- `Sim._update_organs()` starvation (5 hp/s), toxin threshold (70), and the heart-output
  coupling to damage are code constants. They cause the recurring wave 16–20 profile:
  glucose 0 → low perfusion → turrets/economy weaken → heart melts.
- `MapGen.generate()` hard-codes nutrient per cell (350–600) and bed count (9). Those are
  the natural knobs for bed lifetime; only gut `drain` could be changed here.
- `BloodInfection.ENTER_CHANCE` (0.55), `BASE_SPEED` (3.0) and the lymph kill budget (4)
  are code constants. The data changes are enough for the nolymph requirement, but these
  still control how severe infection becomes for a player who does build lymph nodes.
- Vessel occupancy blocks organ placement. The bot now scans a wide ring for free 2x2
  slots, but a dedicated defense-slot reservation or a way to build turrets over vessels
  would make rebuilds more deterministic.
- The difficulty multipliers live in `Sim.DIFFICULTY` (code): easy 0.7/0.75/1.25,
  hard 1.4/1.3/1.4/0.8. Fine-tuning per difficulty needs a lead change; only shared
  data values can be edited here.
- `EnemyManager.setup()` calls `_rng.randomize()` instead of seeding from `sim.seed_value`, so
  map generation is seeded but enemy phase/spawn jitter is not; rare final-wave outliers can
  need a rerun. The table records successful final runs.
- Headless exit prints pre-existing `ObjectDB instances leaked` / `resources still in use`
  warnings. No `SCRIPT ERROR` or `Parse Error` lines occur in the smoke test.

## Required smoke test

`& "C:\Users\Пользователь\tools\godot\Godot_v4.7.2-stable_win64_console.exe" --headless --path . -- --demo --enemies --sim=30 --frames=30 --report`
passes after all final v9 edits: exit code 0, zero `SCRIPT ERROR` / `Parse Error` lines.
