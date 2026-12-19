# Task: content_sac — the Spore Sac (stationary inland spawner) + stem cell data

Files you own: `scripts/simulation/enemy_manager.gd`, `scripts/simulation/wave_manager.gd`,
`data/enemies.json`, `data/waves.json`, `data/organs.json` (ONLY add the `stem_cell` entry + "stem_cell"
in `order`), `locale/enemies.json`.
Read AGENTS.md, enemy_manager.gd, wave_manager.gd, sim.gd (`_update_repair` = role "repair"),
grid.gd, data/*.json, docs/balance_report.md (do not undo its tuning).

## 1. Stem cell organ (data only — the logic already exists in Sim._update_repair)
Add to data/organs.json "organs": `"stem_cell": {"name_ru": "Стволовая клетка", "name_en": "Stem Cell",
"desc_ru": "Чинит органы и сосуды в радиусе 4 клеток, тратя глюкозу.", "desc_en": "Mends organs and
vessels within 4 cells, spending glucose.", "size": [2, 2], "hp": 260, "cost": 100, "role": "repair",
"category": "utility", "flow": 1.5, "o2_use": 1, "glucose_use": 0.1, "repair_radius": 4,
"repair_rate": 10, "glucose_per_hp": 0.02, "color": "#bff5dc", "hotkey": "9"}` and append "stem_cell"
to "order". Sprite already exists at assets/sprites/organs/stem_cell.png.

## 2. Spore Sac enemy (sprite: assets/sprites/enemies/spore_sac.png, draw it unrotated)
- data/enemies.json: `spore_sac` {name_ru "Споровый мешок", name_en "Spore Sac", desc, hp 420, speed 0,
  damage 0, attack_rate 1, radius 18, biomass_drop 40, behaviour "sac", spawn_interval 9,
  spawn_enemy "spore_mite", max_children 6, creep_radius 1.5, color "#6a3a9a"}.
- enemy_manager.gd behaviour "sac": never moves or paths; every spawn_interval (scaled by sim.speed)
  spawns `spawn_enemy` at its edge if it has < max_children living children; while alive it is a creep
  source: each 0.5 s set `sim.grid.infection[i] = 1.0` for cells within creep_radius and set
  `sim.grid.tissue_dirty = true`; draw a slow breathing pulse + lilac pore glow; turrets can target it
  (it is a normal enemy for get_enemies_in_radius). On death: large shard burst + ring, notify
  `Loc.t("SAC_DESTROYED")` good.
- wave_manager.gd: a group may have `"spawn": "inland"`: choose a random cell that is walkable,
  14..24 cells from the heart centre, ≥ 5 cells from every organ and ≥ 6 from every breach (try 200
  times with sim.rng; fall back to a breach). 5 s before it appears, draw a pulsing violet warning
  circle there and `sim.notify.emit(Loc.t("SAC_SPROUTING"), "warn")`; then spawn the sac.
- data/waves.json: add `{"enemy": "spore_sac", "count": 1, "interval": 1, "spawn": "inland"}` groups to
  campaign waves 8, 11, 17 and 2 sacs on wave 14; keep everything else. Endless inherits them.
- Save/load: sacs are enemies → already saved; make sure behaviour/children survive load.
- locale/enemies.json: SAC_SPROUTING ("Где-то в ткани прорастает споровый мешок!" / "A spore sac is
  sprouting somewhere in the tissue!"), SAC_DESTROYED ("Споровый мешок уничтожен" / "Spore sac destroyed").

Verify: smoke test, `python tools/qa.py --quick` all passed, and a campaign bot run
`--fixed-fps 20 -- --bot --seed=7 --frames=60000` reaches wave 8+ and prints the sac spawn notify
(add a temporary print if needed, remove after). Final answer: summary + QA + bot result.
