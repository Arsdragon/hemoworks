# Task: defense — turret organs and projectiles

Files you own: `scripts/simulation/defense_system.gd`, `locale/defense.json`.
Read AGENTS.md, sim.gd, organ.gd, data/organs.json, fx_layer.gd, enemy_manager.gd (stub; another
agent is implementing it right now — rely only on the documented API:
`world.enemies.get_enemies_in_radius(pos, r)`, `nearest_enemy(pos, r)`, `damage_enemy(e, amount, kind)`;
enemy objects have `pos`, `hp`, `max_hp`, `radius`, `alive`). Get world via `get_tree().current_scene`.

`defense_system.gd` extends Node2D with `setup(sim)`; update at frame rate scaled by `sim.speed`
(skip when `sim.paused`, `sim.ended`, or `get_tree().paused`). For each organ in `sim.organs` with
efficiency > 0.05:
- role `turret_aoe` (mast cell): every `cooldown / efficiency` seconds, if any enemy is within
  `range` cells (range * Grid.CELL px) of `organ.center()` and `sim.spend_glucose(shot_glucose)`
  succeeds: damage all of them by `damage`, draw an expanding soft pink shockwave (`world.fx.ring`),
  `Audio.play_sfx("burst", pos)`. Every burst also cleanses tissue creep in range: reduce
  `sim.grid.infection[i]` by 0.25 for cells in range that are not T_NECROTIC, set
  `sim.grid.tissue_dirty = true`. Additionally, even without enemies, every 3 s a mast cell
  cleanses creep in range (costs no glucose) — so players can push back infection.
- role `turret_ranged` (antibody gland): target the nearest enemy in range; every
  `cooldown / efficiency` s spend `shot_glucose` and fire a homing antibody projectile
  (`projectile_speed` px/s) — a small Y-shaped glowing turquoise glyph with a short fading trail.
  On hit `damage_enemy(e, damage, "antibody")` and a small burst. Retarget if the target died;
  projectiles expire after 3 s. `Audio.play_sfx("shot", pos)`.
- role `lymph`: heal other organs within 3 cells by `heal` hp/s × efficiency; draw a faint green
  aura pulse every few seconds.
- Ranged turrets draw a small aim indicator toward their current target.
Keep it cheap (no big allocations per frame). `to_save()` may return {}.

Done when: the smoke test with `--demo --enemies --sim=30` passes with no errors.
