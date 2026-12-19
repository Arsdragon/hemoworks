# Task: achievements — local achievement system (Steam-ready later)

Files you own: `scripts/world/achievement_tracker.gd` (new; world.gd already instantiates it when the
file exists and calls `setup(sim)`), `scripts/ui/achievements_panel.gd` (new), `data/achievements.json`
(new), `locale/achievements.json` (new), and in `scripts/ui/main_menu.gd` ONLY: add an
"Достижения / Achievements" button above "Настройки" that opens the panel.
Read AGENTS.md, sim.gd (signals, `stats`, `mode`, `difficulty`, `mutations`, `grid`, `network`, `blood`),
wave_manager.gd (`wave`, signal `wave_started`), enemy_manager.gd, docs/steam/store_page.md (the
achievement list — implement all 12 with the same ids).

- `data/achievements.json`: {"achievements": {ID: {"name_ru","name_en","desc_ru","desc_en","icon": "heart|vessel|shield|virus|dna|star"}}}
- Persistence: `user://achievements.json` = {"unlocked": {ID: unix_time}, "counters": {"pathogens_caught": n, ...}}
  (load on setup, save on every unlock). Never unlock anything in `--demo`/`--bot`/`--tutbot`/`--stress`
  runs: if `OS.get_cmdline_user_args()` is not empty, track in memory but do not save.
- achievement_tracker.gd (extends Node, `setup(sim)`): checks conditions on `sim.ticked` (cheaply, max
  2x per second), `wave_started`, `game_over`, valve toggles (watch `sim.grid.valve_closed` changes or
  poll), etc. On unlock: a soft toast panel sliding in at the bottom-right above the evolution button
  (CanvasLayer layer 7): icon glyph drawn in code + "Достижение получено" + name; `Audio.play_sfx("notify_good")`.
- Conditions: FIRST_PULSE (any connected vessel), TUTORIAL (`Game.settings.tutorial_done` became true
  while in tutorial mode or at its end), ARTERY (>= 20 artery cells), QUARANTINE (a closed valve has
  pathogens on its upstream side — i.e. any pathogen in a vessel cell adjacent to a closed valve),
  WAVE10 (reach wave 11 alive or win), MOTHER (a spore_mother died — watch enemies list), CAMPAIGN (win
  campaign), HARD (win campaign on hard), NO_LOSS (win campaign with stats.organs_lost == 0),
  EVOLVED (6 mutations), CHRONIC30 (endless wave >= 30), CLEAN_BLOOD (lifetime pathogens caught >= 500,
  stored in counters; add the delta of `sim.stats.pathogens_caught`).
- achievements_panel.gd (class_name AchievementsPanel, extends PanelContainer, signal `closed`): grid of
  cards (unlocked = bright with date, locked = dim with description), progress "5 / 12". Uses UITheme.
Verify: smoke test + `python tools/qa.py --quick` → all passed. Final answer: summary + QA line.
