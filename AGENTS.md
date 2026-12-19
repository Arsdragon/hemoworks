# HEMOWORKS — agent guide

2D top-down factory/tower-defense on a grid (Mindustry-like genre, original game).
You are the immune system of a living space ark. Instead of conveyors you draw **blood vessels**
from the **heart** to **organs**. Enemies (infection) attack organs and can ride your own vessels.
Art style: soft pastel "bioluminescent coral reef" — no gore, no blood splatter, rounded shapes.

Engine: **Godot 4.7.2**, GDScript, Compatibility renderer. Cell size 32 px. Map 72x56 cells.

## Commands (PowerShell)
Godot console exe: `C:\Users\Пользователь\tools\godot\Godot_v4.7.2-stable_win64_console.exe`

Smoke test (MUST pass with zero `SCRIPT ERROR` / `Parse Error` lines before you finish):
```
& "C:\Users\Пользователь\tools\godot\Godot_v4.7.2-stable_win64_console.exe" --headless --path . -- --demo --enemies --sim=30 --frames=30 --report
```
Debug args (see `scripts/world/debug_shot.gd`): `--demo` builds a demo base, `--infect` injects
pathogens, `--enemies` spawns enemies, `--sim=SECONDS` fast-forwards, `--report` prints vitals.
If you add a new script with `class_name`, run once with `--import` first:
`& "<godot>" --headless --path . --import`

## Hard rules
1. **Only edit the files listed in your task.** Core files belong to the lead (see below). If you
   need a core change, do NOT make it — describe it at the end of your final answer under
   `CORE REQUESTS:`.
2. Do not edit `project.godot`. Do not create autoloads. Create audio buses / input in code.
3. Build UI and nodes **in code** (`Control.new()`, `add_child`). No hand-written complex `.tscn`.
4. GDScript typing: never write `var x := <expr>` when `<expr>` involves an untyped value
   (`sim.something`, an Array element, a Dictionary value, `o.num()` on an untyped `o`).
   Write `var x: float = ...` instead. This is the #1 parse error.
5. All player-visible text goes through `Loc.t("KEY")`. Add your keys to your own file
   `locale/<your_task>.json` in the form `{"KEY": {"ru": "...", "en": "..."}}`. Russian first.
   Data names: `Loc.field(def, "name")` reads `name_ru` / `name_en`.
6. Balance numbers live in `data/*.json`, not hard-coded.
7. Do not commit to git. Do not delete files you do not own.
8. Keep it soft and readable: rounded shapes, pastel colors from `UITheme` constants.

## Architecture
```
scripts/core/      loc.gd (Loc), defs.gd (Defs), game.gd (Game), audio.gd (Audio)   [autoloads]
scripts/simulation sim.gd (Sim), grid.gd (Grid), organ.gd (Organ), vessel_network.gd,
                   blood_infection.gd, map_gen.gd                                    [LEAD]
                   enemy_manager.gd, wave_manager.gd, defense_system.gd               [agents]
scripts/view/      map_view.gd + shaders/map.gdshader, organ_layer.gd, blood_view.gd [LEAD]
                   fx_layer.gd (FxLayer: ring/burst/float_text helpers)
scripts/world/     world.gd (scene root, builds everything) [LEAD], camera_controller.gd,
                   build_tool.gd [agents], debug_shot.gd [LEAD]
scripts/ui/        ui_theme.gd (UITheme) [LEAD], hud.gd, main_menu.gd, ... [agents]
data/              organs.json [LEAD], enemies.json, waves.json, mutations.json
locale/            core.json [LEAD], one json per agent
```
Scenes: `scenes/main.tscn` (main menu, script `scripts/ui/main_menu.gd`) and `scenes/world.tscn`
(script `world.gd`). `world.gd` creates children in this draw order: MapView, OrganLayer, BloodView,
Enemies, Defense, Fx, BuildTool, Camera, Waves, HUD — and calls `setup(sim)` on each.
From any node: `var world = get_tree().current_scene` gives `world.sim`, `world.enemies`,
`world.defense`, `world.fx`, `world.build_tool`, `world.camera`, `world.waves`, `world.hud`,
`world.map_view` (`map_view.show_grid`, `map_view.hover_cell` are settable).

### Sim (scripts/simulation/sim.gd) — the model, fixed 10 Hz tick
Fields: `grid: Grid`, `organs: Array[Organ]`, `organ_by_id`, `heart: Organ`, `network: VesselNetwork`,
`blood: BloodInfection`, `rng`, `biomass`, `glucose` (cap `Sim.GLUCOSE_CAP`), `toxins` (0..100),
`oxygen` (0..1), `heart_bpm` (50..140), `o2_supply`, `o2_demand`, `glucose_income`,
`glucose_upkeep`, `biomass_income`, `toxin_rate`, `starving`, `time`, `beat_clock`,
`paused` (bool; building still allowed), `speed` (1/2/3), `ended`, `mode` ("campaign"|"endless"|"sandbox"),
`genes`, `systems` (dict of saveable systems).
Signals: `ticked`, `organ_added(o)`, `organ_removed(o, destroyed)`, `organ_infected(o)`,
`vessels_changed`, `tissue_changed`, `vessel_ruptured(cell)`, `pathogen_killed(pos)`, `beat`,
`notify(text, kind)` kind = info|good|warn|bad, `game_over(victory)`.
Build API (all `can_*` return "" if allowed, else a Loc key like "E_NO_BIOMASS"):
`can_place_organ(def_id, cell)`, `place_organ(def_id, cell) -> Organ`, `can_place_vessel(cell, kind)`,
`place_vessel(cell, kind) -> bool` (kind = "vessel"|"artery"|"valve"; placing over another type upgrades),
`remove_at(cell) -> bool` (50% refund), `toggle_valve(cell)`, `toggle_organ(o)`, `organ_at(cell)`,
`organ_cost(def_id)`, `vessel_cost(kind)`, `get_cell_info(cell) -> Dictionary`,
`set_bpm(v)`, `spend_glucose(x) -> bool`, `add_biomass(x)`, `add_glucose(x)`,
`damage_vessel(cell, amount)`, `end_game(victory)`, `save_to_file(path)`, `Sim.read_save_file(path)`.
`get_cell_info` keys: cell, tissue, nutrient, infection, vessel, and for vessels: vessel_kind, dist,
load, capacity, stress, hp, valve_closed, pressure; plus `organ` (Organ) when occupied.

### Grid (scripts/simulation/grid.gd)
`Grid.CELL = 32`. Tissue: `T_VOID, T_TISSUE, T_NUTRIENT, T_NECROTIC, T_WALL`. Vessel: `V_NONE,
V_VESSEL, V_ARTERY, V_VALVE`. Flat arrays: `tissue, nutrient, infection (0..1 creep), vessel,
vessel_hp, valve_closed, occupant (organ id or -1)`. `breaches: Array[Vector2i]` = wound cells on
the rim where waves enter. Helpers: `idx(c)`, `cell_of(i)`, `in_bounds(c)`, `get_tissue(c)`,
`get_occupant(c)`, `is_walkable(c)` (solid ground without organ), `is_solid_ground(c)`,
`conducts(c)`, static `Grid.cell_center(c) -> Vector2`, `Grid.world_to_cell(p) -> Vector2i`.
`grid.occupancy_dirty` becomes true whenever organs are added/removed (pathfinding can watch it).

### Organ (scripts/simulation/organ.gd)
`id, def_id, def (dict from data/organs.json), cell, size, hp, max_hp, connected, dist, perfusion,
efficiency (0..1.6: use it to scale fire rate etc.), status (Array[String] problem keys -> Loc key
"S_" + key.to_upper()), enabled, infection, cooldown, data (free dict)`.
Methods: `is_heart()`, `has_role(r)` (roles: heart, lung, harvester, liver, wall, turret_aoe,
turret_ranged, lymph, nerve), `cells()`, `contains(c)`, `center() -> Vector2 px`, `rect() -> Rect2 px`,
`border_cells()`, `num(key, default)`, `damage(x)`, `heal(x)`.

### Other autoloads
`Defs.organs`, `Defs.organ_order` (build menu order), `Defs.vessels`, `Defs.enemies`, `Defs.waves`,
`Defs.mutations`, `Defs.organ(id)`, `Defs.enemy(id)`, `Defs.num(d, key, def)`, `Defs.color(d, "color")`.
`Game.settings` dict (lang, vol_master, vol_music, vol_sfx, vol_ui, fullscreen, high_contrast,
reduced_motion, edge_scroll, homeostasis_assist, tutorial_done), `Game.set_setting(k, v)`,
`Game.start_game(mode, seed=0, load_path="")`, `Game.go_to_menu()`, `Game.sim`, signal `Game.sim_started(sim)`.
`Audio.play_sfx(name, pos = null)`, `Audio.play_music(name)`, `Audio.apply_volumes()`.
SFX names used by everybody: place, remove, error, valve, click, hover, wave_start, enemy_die, enemy_hit,
organ_lost, shot, burst, rupture, pathogen_kill, notify_bad, notify_good, victory, defeat, heartbeat.

### Enemy API (implemented in scripts/simulation/enemy_manager.gd)
Enemy objects expose: `def_id`, `def`, `pos: Vector2`, `hp`, `max_hp`, `radius`, `alive: bool`.
Manager: `spawn(id, pos) -> Object`, `get_enemies_in_radius(pos, r) -> Array`, `nearest_enemy(pos, r)`,
`damage_enemy(e, amount, kind="")`, `count()`, `enemies: Array`, `to_save()`, `from_save(d)`.
