# Task: build_qol — quality-of-life for building

Files you own: `scripts/world/build_tool.gd`, `locale/build.json`.
Read AGENTS.md, build_tool.gd fully, sim.gd (build API: place_organ, place_vessel, remove_at,
organ_cost, vessel_cost, can_place_*; `stats["organs_built"]`), organ.gd (`border_cells()`),
grid.gd (`conducts`), data/organs.json (`range`, `radius`, `repair_radius`, `filter_radius`).
Keep the public API and all current behaviour.

1. **Undo (Ctrl+Z)**: keep a stack (max 20) of the player's recent build actions: placed organ (id,
   cell), placed vessel cells (list with previous vessel type per cell — upgrades must restore the old
   type), each with the biomass it cost and a timestamp (`sim.time`). Ctrl+Z reverts the newest action
   if it is younger than 15 s of game time: remove what was placed (use grid/sim API: `sim.remove_at`,
   or `sim.place_vessel(cell, old_kind)` for upgrades) and refund 100% of what it cost (adjust
   `sim.biomass` for the difference to the 50% refund remove_at gives). Older actions → a small
   "Слишком поздно отменять" float text. Never undo enemy-caused changes. Play "remove".
2. **Connection preview on the organ ghost**: while placing an organ that needs blood (`flow` > 0),
   for each of its `border_cells()` that `sim.grid.conducts(c)` draw a small glowing green dot (the
   port it will plug into); if there is none, draw a soft amber warning text under the ghost
   "Нет сосуда рядом — орган не будет работать" (still allow placing).
3. **Coverage preview**: while placing a turret (`turret_aoe`/`turret_ranged`) also draw faint range
   circles of all existing turrets (thin, 25% alpha) so the player sees gaps; same for lymph nodes
   (`filter_radius`) and stem cells (`repair_radius`) when placing those.
4. **Path cost clarity**: while dragging vessels show the cell count and total cost, and the cells that
   will be upgrades (vessel→artery) in a slightly different tint with "улучшение" in the label.
5. **Esc / right-click** still cancel; Ctrl+Z also works while paused.
Texts via Loc in locale/build.json (ru + en).
Verify: smoke test + `python tools/qa.py --quick` → all passed. Final answer: summary + QA line.
