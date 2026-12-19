# Task: tutorial_level — a dedicated learning level

Files you own: `scripts/ui/tutorial_level.gd` (stub exists), `locale/tutorial_level.json`,
`scripts/ui/main_menu.gd` and `scripts/ui/menu_new_game.gd` (ONLY to add the "Обучение / Tutorial"
entry), `locale/menu.json` (only new keys), `scripts/ui/hud.gd` (ONLY: when `sim.mode == "tutorial"`
hide `_goal_panel` and `_call_wave_button`, and show "Обучение" instead of the wave text).
Read AGENTS.md, then: sim.gd, map_gen.gd (TUT_* constants!), grid.gd, organ.gd, world.gd,
debug_shot.gd, tutorial.gd (the old campaign overlay — reuse its visual style: rounded panel,
pulsing turquoise world highlight, off-screen arrow), hud.gd (node vars `_root`, `_pulse_box`,
`_bpm_slider`, `_vitals`, `_build_buttons` (dict id -> Button), `_inspector_content`), evolution_panel.gd
(`is_open`, `open()`), enemy_manager.gd (`spawn(id, pos)`, `count()`), build_tool.gd (`selected`,
`hover_cell`, `selection_changed`).

## How the level starts
`Game.start_game("tutorial")` → world.gd builds a normal world with `sim.mode == "tutorial"` on a small
handmade map (`MapGen.generate_tutorial()`), and instantiates `tutorial_level.gd` as `world.tutorial`.
In this mode there are NO automatic waves and the heart cannot die. Test it with:
`& "<godot console>" --headless --path . -- --mode=tutorial --sim=5 --frames=30 --report`
(and with a window: `& "<godot console>" --path . -- --mode=tutorial --frames=200000` to click through).

## Main menu
Add an "Обучение" / "Tutorial" button as the FIRST button of the main menu (and a highlighted hint
under it while `Game.settings.tutorial_done` is false: "Новичок? Начни отсюда"). It calls
`Game.start_game("tutorial")`.

## Lesson UI (tutorial_level.gd extends CanvasLayer, layer = 6, process_mode ALWAYS, `setup(sim)`)
- A lesson card bottom-left (not covering the bottom-center build palette or the right inspector):
  chapter label ("Глава 2 · Сосуды"), step counter, title, 1-4 short friendly sentences (Russian
  first, English in the json), a "Далее" button for info steps, "Назад" to re-read the previous info
  step, and a small "Выйти из обучения" link (back to menu with a confirm).
- A goal line with a checkbox ("☐ Проложите сосуд к отмеченной клетке" → "☑" when done) and a short
  green "Готово!" flash + `Audio.play_sfx("notify_good")` when a goal completes, then auto-advance
  after ~1 s.
- World highlight: pulsing turquoise ring/rect around a world cell or rect (convert with
  `get_viewport().get_canvas_transform()`), arrow at the screen edge when off-screen. UI highlight:
  pulsing outline around a HUD Control's `get_global_rect()` (e.g. `world.hud._pulse_box`,
  `world.hud._build_buttons["vessel"]`, `world.hud._inspector_content.get_parent()`); always check the
  vars exist with `"_x" in hud`.
- While an info step is shown, keep `sim.paused = true` (reading is not punished); during practice
  steps `sim.paused = false`. Building is allowed while paused anyway.
- Keep `sim.biomass >= 300` during the whole tutorial (top it up silently) so the player never gets stuck.

## Lessons (implement all, data-driven: an Array of step dictionaries with keys
`chapter, title, text, goal_text, check: Callable, on_enter: Callable, highlight_cell/rect/ui, info: bool`)
Chapter 1 · Ковчег
 1. Welcome: the Ark is a living ship, you are its immune system. Highlight the heart: "Это Сердце. Если
    оно погибнет — Ковчег умрёт (здесь, в обучении, — нет)". [info]
 2. Camera: WASD/стрелки, колесо — зум, средняя кнопка — перетаскивание. Goal: camera moved > 200 px or
    zoom changed (compare with the value at step start).
 3. Monitor: highlight the top bar — pulse, perfusion, oxygen, toxins, glucose, biomass, what each means
    in one line. [info]
Chapter 2 · Сосуды
 4. "Органы живут только на крови. Нажмите V (или кнопку сосуда внизу — подсветить её) и протяните сосуд
    от сердца до отмеченной клетки." Highlight `MapGen.TUT_VESSEL_TARGET`. Goal:
    `sim.network.dist[sim.grid.idx(TUT_VESSEL_TARGET)] >= 1`.
 5. "Видите волну? Это пульс — кровь бежит от сердца. Серый сосуд — не подключён к сердцу. Чем дальше
    орган от сердца, тем ниже давление." [info]
Chapter 3 · Кислород
 6. "Постройте лёгкое (1) вплотную к сосуду" — highlight `TUT_LUNG_SPOT` as a 2x2 rect. Goal: a lung
    exists with `connected == true`.
 7. "Все органы дышат. Одно лёгкое кормит кислородом 3–4 органа. Наведите мышь на лёгкое — справа
    инспектор покажет его работу и проблемы." Highlight the inspector. Goal: build_tool.hover_cell is
    inside a lung (or Далее after 8 s).
Chapter 4 · Глюкоза и биомасса
 8. "Глюкоза — топливо органов, биомасса — стройматериал. Их даёт кишечник (2), и только на янтарных
    залежах. Постройте его на подсвеченных залежах и соедините сосудом." Highlight `TUT_NUTRIENT` 2x2.
    Goal: a gut with connected and efficiency > 0.2.
 9. "Залежи конечны: по мере истощения стройте новые кишечники на других залежах." Highlight
    `TUT_NUTRIENT_FAR`. [info]
Chapter 5 · Токсины
10. on_enter: `sim.toxins = 50.0`. "Органы выделяют токсины. Уровень вырос до 50% — органы слабеют.
    Постройте печень (3)." Highlight the toxins vital. Goal: a connected liver exists and `sim.toxin_rate < 0`.
Chapter 6 · Нагрузка
11. on_enter: build (free, using sim API, then refund biomass) a demo branch: vessel from
    `TUT_DEMO_BRANCH` straight up 4 cells, then right 10 cells, and 4 organs (2 lungs, a nerve node,
    a lymph node) touching that branch so its first cells carry > 8 load. Highlight the overloaded cells
    (cells in `sim.network.order` with `stress > 1`). "Сосуд пропускает 8 единиц, орган берёт 2–2.5.
    Видите оранжевое свечение? Сосуд перегружен — органы недополучают кровь, а сосуд скоро лопнет.
    Выберите артерию (R) и проведите её поверх перегруженных клеток." Goal: `sim.network.max_stress < 1.0`
    for 2 s.
12. "Пульс (ползунок сверху): чаще — больше крови и дальше давление, но сосуды напрягаются и глюкоза
    тратится быстрее." Highlight `_bpm_slider`. [info]
Chapter 7 · Оборона
13. "Зараза приходит из ран на краю тела (фиолетовое пятно справа). Враги идут к сердцу." Highlight
    `sim.grid.breaches[0]`. [info]
14. "Постройте тучную клетку (5) у прохода между хрящами и подключите её." Highlight `TUT_CHOKE` 2x2.
    Goal: a connected mast cell exists.
15. on_enter: spawn 4 `spore_mite` at the breach (one every 1.5 s). "Враги идут! Тучная клетка бьёт всех
    вокруг." Goal: all spawned enemies dead (`world.enemies.count() == 0`) and at least 3 s passed.
16. "Железа антител (6) стреляет далеко, мембраны (4) — живые стены, сами зарастают. Поставьте 3
    мембраны (Shift+тянуть) рядом с проходом." Goal: >= 3 membranes exist.
Chapter 8 · Кровь — их шоссе
17. on_enter: make sure there is a vessel line toward `TUT_PHAGE_SPOT` (build one free if needed from the
    nearest connected vessel), then spawn 2 `phage` next to it. "Фаги не кусают. Они ныряют в ваши
    сосуды и плывут вниз по течению к органам. Заражённый орган сам начнёт плодить заразу." Highlight
    the pathogens (positions from `sim.blood.pathogens` via `sim.blood.position_of(p)`). [info]
18. "Лимфоузел (7) рядом с сосудом ловит заразу. А клапан (C) можно закрыть щелчком — он отрежет ветку
    от заразы (и от крови!). Постройте лимфоузел у главного сосуда." Goal: a connected lymph node
    exists and `sim.blood.count() == 0` (top-up: if no pathogens and none killed yet, inject 3 more so
    the player sees the node catch them).
Chapter 9 · Эволюция
19. on_enter: `sim.genes += 2`. "За каждую отбитую волну Ковчег получает ген. Откройте Эволюцию (E) и
    выберите мутацию — у каждой есть плюс и минус." Goal: `sim.mutations.size() > 0`.
Chapter 10 · Экзамен
20. on_enter: spawn 6 spore_mites + 2 phages at the breach over 10 s. "Последняя проверка: отбейте
    волну." Goal: `world.enemies.count() == 0` and `sim.blood.count() == 0` after all spawned.
21. Final card: "Обучение пройдено! Вы знаете всё, чтобы спасти Ковчег." `Game.set_setting("tutorial_done",
    true)`. Buttons: "Начать кампанию" (`Game.start_game("campaign")`) and "В меню" (`Game.go_to_menu()`).

Robustness: every check must tolerate missing systems (`"enemies" in world`, `has_method`), never
crash if the player deletes things (e.g. removes the lung later — just keep going). Don't block the
player: every practice step also gets a "Пропустить шаг" link after 25 s.
Texts: short, warm, clear, no walls of text (max ~4 lines per card). All via Loc keys in
`locale/tutorial_level.json` (ru + en).

Done when: the headless tutorial run and the normal smoke test from AGENTS.md both pass with zero
SCRIPT ERROR / Parse Error. Final answer: list of steps implemented + anything you could not do.
