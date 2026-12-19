# Task: campaign_ui — the Ark map (campaign levels) and the Genome tree (DNA upgrades)

The game now has meta progression between runs. The data and logic are done (lead): read
`scripts/core/meta.gd` (autoload `Meta`), `data/campaign.json`, `data/genome.json`,
`locale/meta.json`, and in `scripts/core/game.gd` the functions `start_level(level_id, difficulty)`,
`go_to_campaign_map()` and the flag `Game.open_campaign_map`. Also read AGENTS.md, `scripts/ui/ui_theme.gd`,
`scripts/ui/achievements_panel.gd` and `scripts/ui/codex_panel.gd` (reuse their look: rounded dark
panels, pastel accents, UITheme fonts/colours), `scripts/ui/main_menu.gd`, `scripts/ui/menu_new_game.gd`.

## Files you own
- `scripts/ui/campaign_map.gd` (new): `class_name CampaignMap extends PanelContainer`, `signal closed`.
- `scripts/ui/genome_panel.gd` (new): `class_name GenomePanel extends PanelContainer`, `signal closed`.
- `locale/campaign_ui.json` (new): every string you show, ru + en.
- In `scripts/ui/main_menu.gd` ONLY: the wiring described below.
- In `scripts/ui/menu_new_game.gd` ONLY: the campaign mode button opens the map (see below).
Do not edit any other file. Meta API is read-only for you (call it, do not change it).

## 1. CampaignMap ("Карта Ковчега" / "Ark map")
Large centred panel (about 1300x780 at 1600x900, scaling with the window), built in code.
- Top bar: title, DNA counter (`Meta.dna()`, with a small DNA helix glyph drawn in code), a
  "Геном" button that opens GenomePanel on top (when it closes, refresh the map), and "Назад".
- Map area: a stylised cross-section of the living Ark drawn in `_draw()` — a big soft rounded hull
  shape with a few inner chambers (pastel pinks/lilacs on a dark plum background, like the game).
  Each level of `Meta.levels` is a node at (x, y) = level["x"], level["y"] (fractions of the map
  area). Consecutive levels are joined by a glowing vessel path (a smooth curve, pink when the next
  level is unlocked, grey when locked) with a little pulse travelling along unlocked segments.
- Node states: locked (`not Meta.level_unlocked(id)`: grey, padlock glyph), open (pulsing ring),
  won (`Meta.level_won(id)`: filled, with 0..3 stars from `Meta.level_stars(id)` under it).
  The next level to play (`Meta.next_level_id()`) is selected when the map opens.
- Clicking a node selects it; the right side shows a card: level name (`Loc.field(level, "name")`),
  description (`Loc.field(level, "desc")`), number of waves (`level["waves"].size()`), enemy strength
  (`level["hp"]`, `level["count"]` as "+10%" style text when != 1), special conditions from
  `level["mods"]` with friendly localized lines (keys used: `toxin_out` = toxins, `o2_out` = oxygen from
  lungs, `pathogen_speed` = germ speed in the blood; show "×1.5" / "−20%"), reward "+N ДНК" plus
  "+M за первую победу" if not won yet, best stars, a difficulty selector (easy/normal/hard, default
  `Game.settings["difficulty"]`, store the choice with `Game.set_setting("difficulty", id)`), and a big
  "Начать" button → `Game.start_level(id, difficulty)`. Locked levels show "Пройдите предыдущий отсек".
- Keyboard: Esc closes (emit `closed`), arrows/Tab move between nodes, Enter starts the selected level.

## 2. GenomePanel ("Геном" / "Genome")
Large centred panel (about 1200x760).
- Top: title, DNA counter, a one-line hint ("ДНК даётся за прохождение отсеков Ковчега").
- Body: one column per branch of `Meta.branches` (name + colour), nodes of `Meta.nodes` in that
  branch placed by `node["tier"]` (0 top .. 2 bottom). Lines connect each node to its `requires`.
- Node look: round button ~64 px. If the node has `"unlock"` (an organ id) draw that organ's sprite
  `res://assets/sprites/organs/<id>.png`; otherwise draw a simple glyph in code per branch
  (heart / shield / cell / droplet). States: owned (`Meta.owns(id)`: bright, check mark), available
  (`Meta.can_buy(id) == ""`: pulsing outline), too expensive (`"G_NO_DNA"`: normal but cost in red),
  locked (`"G_LOCKED"`: dim). Show the cost under each node.
- Selecting a node shows a detail card: name, description (`Loc.field(node, "desc")`), cost, state
  text (`Loc.t(Meta.can_buy(id))` when not buyable), and a "Изучить — N ДНК" button →
  `Meta.buy(id)`; on success play `Audio.play_sfx("notify_good")`, flash the node, refresh everything.
- Esc / "Назад" closes (emit `closed`).

## 3. Wiring in main_menu.gd and menu_new_game.gd
- menu_new_game.gd: pressing the "campaign" mode must NOT start a random game any more. Emit a new
  signal `campaign_requested` instead; main_menu.gd connects it and opens CampaignMap (via the same
  `_open_panel` mechanism as the other panels). Tutorial / endless / sandbox stay as they are.
- main_menu.gd: add a "Геном" button under "Энциклопедия" that opens GenomePanel; add a
  `_open_campaign_map()` helper. In `_ready()` (after the UI is built), if `Game.open_campaign_map` is
  true: set it to false and open the campaign map right away (the result screen's "Ark map" button
  uses this). Also support `--menupanel=campaign` and `--menupanel=genome` in `_debug_shot` like the
  other panels.
- Rebuild texts on `Loc.language_changed`; refresh on `Meta.changed`.

## Quality bar
This is a Steam game: it must look polished and alive (soft glows, gentle pulses, hover feedback,
rounded shapes, no default-grey Godot widgets). Use UITheme colours. Everything built in code.
Typing rule from AGENTS.md: never `var x := <untyped expr>`.

## Verify
1. Smoke test from AGENTS.md: zero SCRIPT ERROR / Parse Error.
2. Screenshots (the window must be placed at 0,0 or 1920-wide shots come out black):
   `& "C:\Users\Пользователь\tools\godot\Godot_v4.7.2-stable_win64_console.exe" --path . --resolution 1600x900 --position 0,0 -- --menushot=C:/Temp/map.png --menupanel=campaign`
   and the same with `--menupanel=genome`. Look at both images and fix anything ugly or overlapping.
   (Debug runs never write the player's profile, so the map shows the default state: first level open.)
3. `python tools/qa.py --quick` must pass.
Final answer: what you built, files changed, the QA line, known issues.
