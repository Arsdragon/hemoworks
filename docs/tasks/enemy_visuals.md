# Task: enemy_visuals — make enemies readable and juicy

Files you own: `scripts/simulation/enemy_manager.gd` (drawing code ONLY — do not change movement,
pathfinding, damage or the public API), `scripts/view/fx_layer.gd` (you may add new effect kinds;
keep `ring`, `burst`, `float_text` signatures).
Read AGENTS.md, enemy_manager.gd, fx_layer.gd, data/enemies.json and look at the sprites in
`assets/sprites/enemies/*.png` (256x256, facing right).

Problem: on screen enemies are tiny dark specks (a spore mite is ~12 px) and hard to read on the
pastel map. Make them read clearly at zoom 1:
- Sprite draw size from the enemy radius with a minimum: mite ~26 px, phage ~22 px, driller ~38 px,
  spore mother ~110 px (derive from `radius` × a factor, clamp to a minimum of 22 px).
- A soft dark-violet drop shadow ellipse under every enemy, and a faint lilac outer glow so the dark
  sprites separate from the tissue.
- Rotate the sprite toward the movement direction smoothly (lerp angle), with a subtle walk wobble /
  squash-stretch (sin of distance travelled). Respect `Game.settings.reduced_motion`.
- Hit feedback: white flash (draw the sprite with a white modulate for 0.08 s) + small
  `world.fx` spark burst in lilac; on death a crystalline shatter: 8-12 small triangle shards flying
  out and fading (add a "shard" kind to FxLayer) + a soft ring.
- HP bar only when damaged, thin rounded, above the enemy; boss keeps its big bar.
- Phage: when it injects into a vessel, play a short "dive" effect (shrinking spiral of dots) at the cell.
- Keep drawing cheap: one `_draw()` for all enemies, no per-frame allocations of textures.
Run the smoke test with `--demo --enemies --sim=10` and make sure there are no errors.
Final answer: what changed.
