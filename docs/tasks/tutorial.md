# Task: tutorial — guided first game

Files you own: `scripts/ui/tutorial.gd`, `locale/tutorial.json`.
Read AGENTS.md, sim.gd, organ.gd, grid.gd, data/organs.json, ui_theme.gd, world.gd.
Other agents are building the HUD (bottom build palette, top vitals bar, right inspector), the build
tool (hotkeys: 1 lung, 2 gut, 3 liver, 4 membrane, 5 mast cell, 6 antibody gland, 7 lymph node,
8 nerve node, V vessel, R artery, C valve, X remove, Q pipette, Esc deselect; drag to draw vessels),
the camera (WASD/arrows, middle mouse drag, wheel zoom) and the wave manager (`world.waves` with
`wave`, `time_to_next`). Use `"prop" in obj` checks for anything from other agents.

`tutorial.gd` extends CanvasLayer (`layer = 4`, `process_mode = PROCESS_MODE_ALWAYS`), `setup(sim)`.
Active only when `sim.mode == "campaign"`, `Game.settings.tutorial_done == false` and `sim.time < 5`
(new game, not a loaded save). Otherwise do nothing (queue_free yourself).

UI: a rounded panel at the bottom-left above the palette area (but not covering the center-bottom
palette): step counter "3/10", title, 1-3 short sentences, a "Next" button for info-only steps,
and a small "Skip tutorial" link (sets `Game.set_setting("tutorial_done", true)` and hides).
A world-space highlight: a soft pulsing turquoise ring drawn at a world position, converted to the
screen with `get_viewport().get_canvas_transform() * world_pos` (draw it in a full-rect Control with
mouse_filter IGNORE). When the target is off-screen, draw an arrow at the screen edge pointing to it.

Steps (auto-advance when the condition is met; check on `sim.ticked`):
1. Welcome — the Ark, you are its immune system; camera controls. [Next]
2. "Draw a vessel from the heart": highlight the heart; done when any vessel cell is connected
   (`sim.network.order.size() >= 4`).
3. "Build a lung (1) touching the vessel": done when a lung exists and is connected.
4. "Build a gut (2) on amber nutrient beds and connect it": highlight the nearest nutrient cell to the
   heart; done when a gut is connected and efficiency > 0.2.
5. "Watch the pulse. Hover an organ — the right panel explains why it works or starves." [Next]
6. "Pulse slider: faster heart = more blood and range, but vessels strain and glucose burns. A vessel
   carries 8, an artery (R) 24. Overloaded vessels glow orange and burst." [Next]
7. "Toxins build up — build a liver (3)": done when a connected liver exists.
8. "The infection comes from the violet wounds on the rim. Build a mast cell (5) or antibody gland (6)
   between the wound and your organs, add membranes (4) as walls": highlight the nearest breach
   (`sim.grid.breaches`); done when any turret organ exists.
9. "Phages ride your vessels! Lymph nodes (7) catch pathogens in nearby vessels; valves (C) can be
   closed with a click to quarantine a branch." [Next]
10. "Each wave gives a gene — spend them in Evolution (E). Good luck!" [Finish] → tutorial_done = true.
While the tutorial is on steps 1-7, keep waves from starting: if `world.waves` has `time_to_next`
and it is < 45, set it to 45 each tick.
Play `Audio.play_sfx("notify_good")` when a step completes. Texts via Loc (ru + en), friendly tone.

Done when: the smoke test passes with no errors.
