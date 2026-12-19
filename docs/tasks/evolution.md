# Task: evolution — mutation tree (12 sidegrades) + panel

Files you own: `data/mutations.json`, `scripts/ui/evolution_panel.gd`, `locale/evolution.json`.
Read AGENTS.md, sim.gd (look at `mods`, `mod()`, `can_mutate()`, `apply_mutation()`, `genes`),
ui_theme.gd, defs.gd, loc.gd.

## data/mutations.json
Format: `{"branches": [{"id", "name_ru", "name_en", "color"}], "mutations": {id: {"branch", "tier" (1..3),
"cost" (genes = tier), "requires": [ids], "name_ru", "name_en", "desc_ru", "desc_en", "effects": {mod_key: multiplier}}}}`.
Effects are MULTIPLIERS applied to `sim.mods`. Supported keys (only use these): vessel_capacity,
vessel_hp, heart_output, heart_upkeep, heart_range, o2_out, glucose_out, biomass_out, toxin_out,
toxin_filter, organ_upkeep, regen, organ_hp, build_cost, creep_decay (lower = creep spreads further),
pathogen_speed, lymph_rate, nutrient_drain, turret_damage, turret_rate, turret_range.
Every mutation is a sidegrade (a bonus AND a cost) — the description must state both clearly.
4 branches × 3 tiers (tier 2 requires tier 1 of the same branch, tier 3 requires tier 2):
- Circulation (Кровообращение, pink): elastic_vessels (vessel_capacity 1.35, vessel_hp 0.7),
  athlete_heart (heart_output 1.3, heart_upkeep 1.4), long_reach (heart_range 1.5, vessel_capacity 0.9).
- Immunity (Иммунитет, turquoise): fever_control (turret_rate 1.3, organ_upkeep 1.2),
  white_blood (lymph_rate 1.6, pathogen_speed 0.8, organ_upkeep 1.1), killer_cells (turret_damage 1.35, turret_range 0.85).
- Metabolism (Метаболизм, amber): symbiotic_flora (glucose_out 1.3, creep_decay 0.8),
  iron_liver (toxin_filter 1.6, glucose_out 0.9), frugal_metabolism (organ_upkeep 0.75, turret_damage 0.85).
- Tissue (Ткань, lavender): regenerative_tissue (regen 1.8, organ_hp 0.9),
  cartilage_armor (organ_hp 1.4, build_cost 1.15), deep_breath (o2_out 1.4, toxin_out 1.2).
Write evocative but short Russian and English names/descriptions (soft biology tone).

## scripts/ui/evolution_panel.gd (extends CanvasLayer, `setup(sim)`, layer above HUD: `layer = 5`)
- A small round button at the bottom-right corner "Эволюция (E)" with a DNA-helix glyph drawn in
  code and a badge showing `sim.genes` when > 0 (gently pulsing when the player can afford something).
- Key E (and the button) toggles a centered panel: 4 columns (branches) × 3 rows (tiers), each node
  a rounded card with name, cost, effects; states: owned (filled, glow), available (outlined, clickable),
  locked (dim, shows requirement). Connector lines between tiers drawn in a custom Control `_draw`.
  Hover shows the full description. Clicking an available node calls `sim.apply_mutation(id)`,
  plays `Audio.play_sfx("notify_good")`, refreshes. Show the current genes count and a hint
  "Гены даются за каждую волну" / "Genes are earned each wave".
- While the panel is open: `sim.paused = true` (restore the previous value on close). Esc closes it.
- Root Control full-rect with `mouse_filter = IGNORE`, panels STOP. `theme = UITheme.get_theme()`.
  `process_mode = PROCESS_MODE_ALWAYS`. Rebuild on `Loc.language_changed`.
- Public API: `toggle()`, `open()`, `close()`, `var is_open`.

Done when: the smoke test passes with no errors. (You can also test by temporarily giving genes in
your own code path, but remove such hacks before finishing.)
