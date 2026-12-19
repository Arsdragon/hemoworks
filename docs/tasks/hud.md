# Task: hud — in-game interface

Files you own: `scripts/ui/hud.gd` (+ optional helpers `scripts/ui/hud_*.gd`), `locale/hud.json`.
Read AGENTS.md first, then sim.gd, organ.gd, ui_theme.gd, data/organs.json, build_tool.gd (API:
`select(item)`, `selected`, signal `selection_changed(item)`, `hover_cell`).

`hud.gd` extends CanvasLayer and has `setup(sim)`. Build all Controls in code and set
`theme = UITheme.get_theme()` on your root Control. The root Control is full-rect with
`mouse_filter = MOUSE_FILTER_IGNORE`; every visible panel uses `MOUSE_FILTER_STOP` so clicks on
panels do not reach the world. Access the world with `get_tree().current_scene`.
Update numbers on `sim.ticked` (10 Hz), not every frame. Listen to `Loc.language_changed` and
rebuild texts.

## Layout ("medical monitor", soft rounded panels, palette from UITheme constants)
1. Top bar (center): vitals with small icons drawn in code and short labels:
   - Pulse: big BPM number + a small animated ECG line (custom Control `_draw`, a spike on every
     `sim.beat`), and a slider 50..140 bound to `sim.set_bpm`. Tooltip explains the trade-off
     (more flow and pressure range vs more vessel stress and glucose use).
   - Perfusion: `sim.network.global_perfusion` as % (tooltip: heart output `network.heart_output`
     vs demand `network.total_demand`).
   - Oxygen % (`sim.oxygen`) with supply/demand in the tooltip.
   - Toxins % (`sim.toxins`) with net rate (`sim.toxin_rate`).
   - Glucose `int(sim.glucose)` / `Sim.GLUCOSE_CAP` with +income −upkeep per second.
   - Biomass `int(sim.biomass)` with +rate/s.
   Values turn WARN/BAD colours on thresholds (oxygen < 0.8 / 0.5, toxins > 40 / 70, glucose < 30,
   perfusion < 0.9 / 0.7) and gently blink when bad.
2. Top-left: wave panel — reads `world.waves` if it has `wave`, `total_waves`, `time_to_next`
   (use `"x" in obj` / `has_method` checks; the wave system is written by another agent right now):
   "Wave 3/20 · next in 0:42" and a button "Call now" calling `world.waves.call_next_wave()` if it exists.
   Speed controls: pause (Space toggles `sim.paused`), x1, x2, x3 (`sim.speed`).
3. Bottom-center: build palette. One square button per item: vessel, artery, valve, then every id
   in `Defs.organ_order`, then "remove". Each shows an icon (texture
   `res://assets/sprites/organs/<id>.png` if it exists, else a coloured circle from
   `Defs.color(def)`), the hotkey (`hotkey` field; artery uses "R") and the cost; dim when
   `sim.biomass` < cost. Click → `world.build_tool.select(id)`; highlight the selected one (listen to
   `selection_changed`). Hover → rich tooltip panel above the palette: name, description
   (`Loc.field(def, "desc")`), cost, size, and key stats (flow demand, o2 use/out, glucose use/out,
   toxins, range/damage when present). Vessel defs are in `Defs.vessels`.
4. Right side: inspector for `world.build_tool.hover_cell` (or a pinned organ: left click on an organ
   when the tool has nothing selected pins it; Esc/click empty unpins). Uses `sim.get_cell_info(cell)`.
   - Organ: name, HP bar, efficiency %, perfusion %, distance to heart, infection %, and the
     list of problems from `organ.status` translated with `Loc.t("S_" + key.to_upper())` (keys exist
     in locale/core.json) in a warning colour — this is how the player understands why an organ starves.
     Buttons: "Switch off/on" (`sim.toggle_organ(o)`), "Remove" (`sim.remove_at(o.cell)`).
   - Vessel: kind, load / capacity, stress % (red > 100%), pressure %, HP, distance; valve open/closed.
   - Tissue: tissue name (`T_*` keys in core.json, index = tissue enum), nutrient left, infection %.
5. Notifications: listen to `sim.notify(text, kind)`; stack toasts top-right under the vitals, fade
   after 5 s, colour by kind, max 5. Play `Audio.play_sfx("notify_bad")` for bad.
6. Pause menu on Esc when `world.build_tool.selected == ""`: `get_tree().paused = true` (HUD root uses
   `process_mode = PROCESS_MODE_ALWAYS`), buttons: Resume, Save (`sim.save_to_file("user://save_manual.json")`
   + toast), Load (`Game.start_game(sim.mode, 0, "user://save_manual.json")` if the file exists),
   Settings (language ru/en toggle, master/music/sfx volume sliders → `Game.set_setting`), Main menu
   (`Game.go_to_menu()`), Quit (`get_tree().quit()`).
7. Game over: on `sim.game_over(victory)` show a centered panel: title (victory / defeat), waves
   survived (if available), time played, buttons "Restart" (`Game.start_game(sim.mode)`) and "Menu".
8. Goal hint line under the top bar for new players, driven by state: no lung → "Build a lung (1) and
   connect it to the heart with a vessel (V)"; no gut → "Build a gut (2) on amber nutrients and
   connect it"; toxins > 30 and no liver → "Build a liver (3)"; no defense organ by 90 s → "Enemies
   come from the violet wounds on the rim — build mast cells (5) and membranes (4)"; else hide.

Done when: smoke test passes with no errors.
