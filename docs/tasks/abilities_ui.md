# Task: abilities_ui — buttons and feedback for active abilities

Files you own: `scripts/ui/hud.gd`, `scripts/ui/hud_widgets.gd`, `locale/hud.json`.
Read AGENTS.md, data/abilities.json, sim.gd section "active abilities" (`can_use_ability(id)`,
`use_ability(id)`, `ability_state[id] = {"cd", "active"}`, `ability_active(id)`, signal
`ability_used(id)`, Defs.abilities / Defs.ability_order), hud.gd (keep everything working).

1. Two round ability buttons (one per id in `Defs.ability_order`) placed in the top-left wave panel
   area (below the speed buttons, or as a small panel right under it). Each shows a glyph drawn in
   code (fever: a flame/thermometer; antibiotic: a capsule pill), the hotkey letter (`hotkey`), a
   radial cooldown sweep while `cd > 0`, a pulsing coloured ring (`color`) while `active > 0` with the
   remaining seconds, and is dimmed when `can_use_ability` != "". Tooltip: name, desc, cooldown,
   glucose cost (Loc.field on the def). Click or hotkey (F / B, ignored while a text field has focus or
   the game is over) → `sim.use_ability(id)`; on failure show the reason `Loc.t(reason)` as a short toast
   and play "error"; on success play "achievement" (fever) / "pathogen_kill" (antibiotic).
2. Feedback: while fever is active, a very soft warm orange vignette pulse on the screen edges (reuse
   or extend your heart-danger vignette ColorRect shader with a colour uniform); on `ability_used("antibiotic")`
   a quick full-screen pale mint flash (0.4 s fade). Respect `reduced_motion` (no pulse, shorter flash).
3. Add F and B to the F1 controls overlay.
Texts via Loc (ru + en). Verify: smoke test + `python tools/qa.py --quick` all passed.
Final answer: summary + QA line.
