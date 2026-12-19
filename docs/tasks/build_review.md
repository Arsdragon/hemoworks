# Task: build_review — review and finish camera + build tool

Files you own: `scripts/world/camera_controller.gd`, `scripts/world/build_tool.gd`, `locale/build.json`.
A weaker model already implemented `docs/tasks/camera_build.md`. Read that spec, then read both files
line by line and act as a strict senior reviewer + fixer:
- Verify EVERY bullet of the spec is implemented and correct (hotkeys incl. artery = R, Q pipette,
  L-shaped vessel drag with per-cell preview and total cost, single-click vessel, valve toggle on
  click, remove-rectangle mode, Shift+drag membranes, ghost colours, range circles, reason text,
  `selection_changed` signal, `hover_cell`, `map_view.hover_cell` / `show_grid` updates, sounds,
  works while `sim.paused`, nothing when `sim.ended`, `_unhandled_input` only).
- Camera: zoom toward the cursor with smooth interpolation, WASD/arrows pan, middle-drag pan,
  edge scroll setting, clamp to map, ignore keys while a Control has focus.
- Look for real bugs: wrong cell math for even/odd footprints, off-by-one in L paths, drag state not
  reset on focus loss / right click, placing on mouse release outside the window, double placement on
  press+release, input consumed when it shouldn't be, per-frame allocations in `_draw`.
- Make the ghost look nice and soft (rounded translucent blob in the organ colour, a subtle outline,
  cost label with a small biomass dot, red tint + reason when invalid).
- Keep the public API exactly: `signal selection_changed(item: String)`, `var selected`,
  `func select(item)`, `var hover_cell: Vector2i`.
Run the smoke test from AGENTS.md; your two files must produce no SCRIPT ERROR / Parse Error
(errors from other files that are still being written by other agents can be ignored — mention them).
Final answer: list of bugs found and fixed.
