# Task: camera_build — camera controls + building tool

Files you own: `scripts/world/camera_controller.gd`, `scripts/world/build_tool.gd`, `locale/build.json`.
Read AGENTS.md first. Read sim.gd, grid.gd, organ.gd, map_view.gd, debug_shot.gd to learn the API.

## camera_controller.gd (extends Camera2D, has `setup(sim)`)
- Starts centered on the heart. WASD + arrow keys pan, middle-mouse drag pans, mouse wheel zooms
  toward the cursor (0.35..2.5, smooth interpolation). Optional edge scrolling when
  `Game.settings.edge_scroll` is true. Clamp position to the map rect (+ some margin).
- Do not react to keys while a Control has keyboard focus (e.g. a text field).

## build_tool.gd (extends Node2D, has `setup(sim)`)
Public API (HUD will call it — keep exact names):
- `signal selection_changed(item: String)`; `var selected := ""`; `func select(item: String)`;
  `var hover_cell: Vector2i`. Items: any organ id from `Defs.organ_order`, "vessel", "artery",
  "valve", "remove", or "" (nothing).
Behaviour (use `_unhandled_input`, so clicks on UI panels never reach the world):
- Hotkeys: organs by their `hotkey` field in data/organs.json (1..8), V vessel, C valve,
  R artery, X remove mode, Esc / right-click = deselect. Q = pipette (select the type under the cursor).
  (Artery hotkey is "R" in data/organs.json because A is camera-left in WASD.
- Update `world.map_view.hover_cell` and set `world.map_view.show_grid = selected != ""`.
- Organ placement: ghost of the footprint at the cursor (footprint centered under the mouse),
  green if `sim.can_place_organ` returns "", red otherwise; draw the organ colour (`Defs.color(def)`)
  as a soft translucent rounded blob; show cost and, if invalid, the reason `Loc.t(reason)` next to
  the cursor. Draw the range circle for organs with `range` (cells) or `radius` (nerve node).
  Left click places (`sim.place_organ`) — keep the selection so the player can place several.
  Hold Shift + drag to paint membranes along a line.
- Vessel/artery/valve: left-press starts a drag; the path is an L-shape (first along the axis with
  the larger delta, then the other) from the start cell to the hover cell. Preview every cell of the
  path (valid = soft pink, invalid = red) and the total cost. On release place all valid cells with
  `sim.place_vessel(c, kind)`. A single click places one cell.
- Clicking an existing valve with nothing selected (or with "valve" selected on an existing valve)
  toggles it (`sim.toggle_valve`).
- Remove mode ("remove"): drag a rectangle, remove everything inside with `sim.remove_at`
  (never the heart). Preview rectangle in red.
- Sounds: `Audio.play_sfx("place")`, "remove", "error" (invalid click), "valve".
- Works while `sim.paused` is true. Do nothing when `sim.ended`.
- Draw everything in `_draw()` with `queue_redraw()` in `_process`. Font: `ThemeDB.fallback_font`.

Done when: smoke test passes with no errors; code is clean with brief comments.
