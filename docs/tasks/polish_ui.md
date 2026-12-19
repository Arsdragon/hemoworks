# Task: polish_ui — Steam-quality feedback in the HUD

Files you own: `scripts/ui/hud.gd`, `scripts/ui/hud_widgets.gd`, `locale/hud.json`.
Read AGENTS.md, hud.gd fully, sim.gd (`stats` dict, signals), wave_manager.gd (`wave`, `total_waves`,
`time_to_next`, signal `wave_started(n)`; waves data in data/waves.json, group "enemy" ids),
evolution_panel.gd (`is_open`), ui_theme.gd. Keep everything that already works.

Add, all soft and readable (UITheme palette, rounded, gentle tweens, respect
`Game.settings.reduced_motion` = shorter/no motion):
1. **Wave banner**: on `world.waves.wave_started(n)` a wide rounded banner slides down from the top
   centre under the vitals bar: "Волна 5 / 20" (endless: "Волна 23") + a row of small enemy icons with
   counts for that wave (sprite `res://assets/sprites/enemies/<id>.png` or a violet dot) — stays 3 s,
   fades out. If the wave contains `spore_mother`, a second line in warning colour:
   "Споровая Мать приближается!" and the banner pulses.
2. **Countdown chip**: when `time_to_next < 10` show a small pulsing "Волна через 7…" chip near the
   wave panel; play `Audio.play_sfx("click")` each second for the last 3 s.
3. **Heart danger vignette**: full-screen soft red-violet vignette (a ColorRect with a tiny inline
   canvas_item shader: radial alpha only at the edges, mouse_filter IGNORE) whose strength rises when
   `sim.heart.hp / sim.heart.max_hp < 0.4` and pulses with `sim.beat`. Off otherwise.
4. **Genes reminder**: when `sim.genes > 0` and the evolution panel is closed, a small toast once per
   wave: "Доступна мутация — нажми E".
5. **End screen upgrade** (the existing game-over panel): title + subtitle by result, then a stats grid
   from `sim.stats` (врагов уничтожено, органов построено, органов потеряно, разрывов сосудов, заразы
   поймано, волна, время партии mm:ss, сложность `sim.difficulty`), a 1-3 star rating for victories
   (3★: heart > 70% HP, 2★: > 35%, else 1★) drawn as soft stars, buttons "Ещё раз" / "В меню".
   On victory spawn a gentle confetti of pastel petals in the UI (a Control drawing ~60 falling
   rotating ellipses for 4 s).
6. **Controls overlay**: F1 or "?" button (top-right corner, small round) toggles a panel listing all
   controls (camera, building hotkeys 1-8, V/R/C/X/Q, Space pause, 1x/2x/3x, E evolution, Esc,
   Shift+drag membranes, click valve to toggle). Also add one line hint "F1 — управление" in the
   pause menu.
7. **Hover feedback**: buttons in the build palette scale to 1.06 on hover (tween) and play
   `Audio.play_sfx("hover")` (throttled).
All texts via Loc (ru first + en) in locale/hud.json.

Verify: smoke test from AGENTS.md (zero SCRIPT ERROR / Parse Error), and
`python tools/qa.py --quick` must print `QA: N/N passed`.
Final answer: what you added + QA line.
