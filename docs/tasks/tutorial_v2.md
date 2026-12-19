# Task: tutorial_v2 — "place it like this → watch it work" + difficulty selector

Files you own: `scripts/ui/tutorial_level.gd` (REWRITE the lesson list and add the blueprint/demo
features; keep the card UI, highlight/arrow drawing and exit/confirm code you like),
`locale/tutorial_level.json`, `scripts/ui/menu_new_game.gd` + `locale/menu.json` (difficulty selector only).
Read AGENTS.md, `scripts/simulation/map_gen.gd` (TUT_PLAN, plan_cells, plan_done, plan_build!),
sim.gd (`difficulty`, `diff()`), the current tutorial_level.gd, debug_tutbot.gd, hud.gd node vars,
build_tool.gd (`select`, `hover_cell`), camera_controller.gd, enemy_manager.gd, blood_infection.gd.

## Goal (from the player)
The tutorial must TEACH by doing: "put THIS exactly HERE (shown as a blueprint) → now watch how it
works (camera shows it, live numbers change, a real attack hits your new defense)". At the end the
player owns a fortified, working base built from `MapGen.TUT_PLAN`. No artificial demo builds.

## New mechanics inside tutorial_level.gd
1. **Blueprint ghosts**: for the current step's plan entry (`MapGen.TUT_PLAN[key]`), draw what to
   build: organs = their sprite (`res://assets/sprites/organs/<id>.png`) at 45% alpha with a pulsing
   turquoise rounded outline and the hotkey in a small badge; vessel/artery path = translucent rounded
   pink cells (artery deeper pink) with small arrows showing the drag direction from `from` to `to`;
   wall = translucent peach cells; valve = a ring. Already-built cells of the entry are not drawn.
   Also draw faint ghosts of ALL later plan entries at 12% alpha when the player holds Tab (optional nice touch).
2. **Build steps** (`"type": "build", "plan": key`): on enter select the right tool
   (`build_tool.select(...)`: organ id, "vessel", "artery", "valve", or "membrane"); goal =
   `MapGen.plan_done(sim, entry)`. After 20 s show a "Построить за меня" button that calls
   `MapGen.plan_build(sim, entry)` so nobody gets stuck. If the player built something in the wrong
   place, say so in the goal line ("Не там — смотри на подсветку") when a matching organ exists elsewhere.
3. **Demo steps** (`"type": "demo"`): sim runs (not paused); smoothly move the camera to a focus cell
   (tween `camera.position` over 0.8 s; then let the player move freely); optional `on_enter` spawns
   enemies (reuse your spawn queue); a **live line** on the card updated every tick from a Callable
   returning a String (e.g. "Глюкоза: +2.0/с · Биомасса: +1.4/с"). Finished when `until` Callable is true
   (or after `min_time`), then the "Далее" button appears (do NOT auto-advance demos — let them watch).
4. **Action steps** (`"type": "action", "bot": "<hint>"`): a goal that is not a plan entry
   (camera moved, valve closed/opened, mutation chosen). The `bot` hint string is for the QA bot:
   one of "camera", "close_valve", "open_valve", "mutation", "antibiotic", "fever".
5. **Info steps** (`"type": "info"`): pause the sim, "Далее"/"Назад".
Every step dict: `type, chapter, title, text, goal_text, plan, focus (Vector2i or null), live
(Callable or null), until (Callable or null), min_time, on_enter (Callable), bot`.
Keep public: `_steps`, `_step`, `_done_time`, `_on_next_pressed()`, `_on_skip_pressed()`,
`_enemy_count()` — the QA bot (scripts/world/debug_tutbot.gd) uses them.

## Lesson script (Russian texts; "ты"; max ~3 short lines per card; English in the json)
Ch1 Ковчег: 1 info welcome (highlight heart) · 2 action camera ("WASD/стрелки, колесо, средняя кнопка")
· 3 info monitor (highlight the top bar: что значит каждый показатель).
Ch2 Сосуды и кислород:
 4 build `trunk`: "Нажми V, зажми мышь у правого края сердца и тяни вправо по подсветке."
 5 demo focus trunk: "Смотри: по сосуду побежал пульс — кровь пошла. Серый сосуд = не подключён." live: nodes in network, load of the first trunk cell "X из 8". min 4 s.
 6 build `lung1`: "Поставь лёгкое (1) над сосудом, вплотную — как на чертеже."
 7 demo focus lung1: "Лёгкое подключилось через манжету и насыщает кровь. Наведи на него мышь — инспектор справа всё покажет." live: "Кислород: +{supply}/с, расход {demand}/с". min 4 s.
Ch3 Еда:
 8 build `west`: "Протяни сосуд от левого края сердца вверх к янтарным залежам."
 9 build `gut1`: "Поставь кишечник (2) на залежи в конце сосуда. Только на янтаре он работает."
 10 demo focus gut1: "Кишечник переваривает залежи: растут глюкоза (топливо органов) и биомасса (стройка)." live: "Глюкоза +X/с · Биомасса +Y/с · В залежи осталось Z". min 6 s.
Ch4 Токсины:
 11 build `liver` (on_enter: `sim.toxins = 50`): "Органы выделяют токсины — уже 50%! Поставь печень (3) у западного сосуда."
 12 demo focus liver: "Печень фильтрует кровь — смотри, токсины падают." live "Токсины: N% (−X/с)". until toxins < 35 (min 5 s).
Ch5 Оборона:
 13 info focus breach (`sim.grid.breaches[0]`): "Зараза идёт из раны справа. Единственный путь к сердцу — проход между хрящами. Там и встретим."
 14 build `trunk2`: "Продли магистраль до прохода."
 15 build `mast`: "Поставь тучную клетку (5) у прохода, под магистралью."
 16 demo focus choke (MapGen.TUT_CHOKE), spawn 3 spore_mites at the breach: "Враги идут! Тучная клетка бьёт волной всех вокруг." live "Врагов: N". until enemies == 0 (and spawn queue empty).
 17 build `wall`: "Закрой проход стеной из мембран (4). Зажми Shift и протяни по линии."
 18 demo focus wall, spawn 5 mites: "Враги грызут стену, а тучная клетка бьёт их. Мембраны сами зарастают за глюкозу." live "Врагов: N · Стена: X% HP". until enemies == 0.
 19 build `gland`: "За стеной поставь железу антител (6) — она стреляет далеко."
 20 demo focus gland, spawn 4 mites + 1 driller: "Железа достаёт врагов ещё на подходе, бурильщика — тоже." until enemies == 0.
Ch6 Нагрузка:
 21 build `lung2`: "Больше органов — больше кислорода нужно. Поставь второе лёгкое под магистралью."
 22 build `nerve`: "Нервный узел (8) ускоряет органы рядом на 25%. Поставь его у защиты."
 23 demo focus Vector2i(13, 14), highlight overloaded cells (stress > 1): "Смотри у сердца: сосуд светится оранжевым — по нему идёт больше крови, чем он держит. Органы недополучают, а сосуд скоро лопнет." live "Нагрузка у сердца: X из 8". min 4 s.
 24 build `artery`: "Нажми R и протяни артерию поверх магистрали — от сердца до развилки. Артерия держит 24."
 25 demo focus Vector2i(13,14): "Теперь нагрузка в норме." live "Нагрузка у сердца: X из 24". Also one line about the pulse slider (highlight `_bpm_slider`): "Пульс сверху: чаще — больше крови, но сосуды напрягаются". min 4 s.
Ch7 Кровь — их шоссе:
 26 build `south`: "Протяни ветку на юг — там вторые залежи."
 27 build `gut2`: "Поставь второй кишечник — экономика удвоится."
 28 build `valve`: "Поставь клапан (C) на эту ветку — им можно перекрыть кровь."
 29 demo focus TUT_PHAGE_SPOT, spawn 2 phages at TUT_PHAGE_SPOT (cell centre): "Фаги не кусают — они ныряют в сосуд и плывут по крови к органам!" live "Заразы в крови: N". until sim.blood.count() > 0 or 8 s.
 30 action close_valve (highlight the valve cell): "Быстро! Щёлкни по клапану — закрой ветку, зараза дальше не пройдёт." goal: `sim.grid.valve_closed[idx] == 1`.
 31 build `lymph`: "Поставь лимфоузел (7) у ветки — он ловит заразу в сосудах вокруг." (keep ≥2 pathogens in the branch while this step is active: if fewer, inject 2 at the valve's branch-side neighbour cell, valve + (0,1); see Revision 2)
 32 action open_valve: "Открой клапан — и смотри, как лимфоузел ловит заразу." goal: valve open AND `sim.blood.count() == 0`. live "Заразы в крови: N".
Ch8 Эволюция:
 33 action mutation (on_enter `sim.genes += 2`): "За каждую волну Ковчег получает ген. Открой Эволюцию (E) и выбери мутацию — у каждой плюс и минус."
Ch9 Экзамен:
 34 demo focus choke, spawn 8 mites + 2 drillers + 3 phages over 15 s: "Экзамен: настоящая волна против твоей базы." live "Врагов: N · Заразы: M". until all spawned, enemies == 0 and blood == 0.
 35 final: zoom the camera out to show the whole base (zoom ~0.7, centre between heart and choke); text sums up the base: "Экономика на западе и юге, магистраль-артерия, стена с тучной клеткой и железой, нервный узел, лимфоузел и клапан. Ты готов!" `Game.set_setting("tutorial_done", true)`; buttons "Начать кампанию" (opens normally — Game.start_game("campaign")) and "В меню".
Keep `sim.biomass >= 300` during the tutorial (silent top-up). Heart cannot die (core does it).

## Difficulty selector (menu_new_game.gd)
In the New Game panel add three toggle buttons "Лёгкая / Нормальная / Сложная" (with one-line
descriptions: "Меньше и слабее враги" / "Задуманный баланс" / "Больше и сильнее врагов, меньше
ресурсов"). Selection saved via `Game.set_setting("difficulty", "easy"|"normal"|"hard")`;
`Game.start_game(mode, seed)` already reads it.

## Verification (MUST do)
1. Smoke test from AGENTS.md: zero SCRIPT ERROR / Parse Error.
2. QA bot: `& "<godot console>" --headless --path . --fixed-fps 30 -- --mode=tutorial --tutbot --frames=200000`
   must end with `TUTBOT_RESULT ok=39 stuck=[]` (39 steps before the final card; it was 34 before
   Revision 2). The bot is generic:
   build steps → `MapGen.plan_build`, action steps → by `bot` hint, demo/info → waits for "Далее".
   If the bot reports STUCK or ACTION FAILED, fix your step logic (not the bot) and re-run.
Final answer: the TUTBOT_RESULT line and a list of steps.

## Revision 2 (playtest, December 2026): lymph node feed, repair and abilities
The lesson list above is the first version. The level now has 40 steps. What changed and why:

**Layout (MapGen.TUT_PLAN).** The player placed the lymph node while the valve was shut and it got
no blood: its only ports were below the valve. Now the valve is at (21,20) and the lymph node at
(22,19), cells (22..23, 19..20). Its ports are (21,19), fed from the trunk whatever the valve does,
and the valve cell itself. No lymph cell touches (21,21), the only vessel cell below the valve, so
the node is not a bypass around a shut valve. Its filter covers (21,21), where the phages dive in
and where the top-up pathogens go, and the second gut is inside its cure radius.
A new entry `stem` (stem_cell at (26,15), fed from trunk2, next to the mast cell and the gland)
sits after `gland` in TUT_PLAN and in PLAN_ORDER.

**Step flags** (optional keys in a step dict):
- `top_up: true` keeps two pathogens in the branch below the valve while the step runs (the lymph
  build step). It replaced a hard-coded step number.
- `keep_spawns: true` keeps the previous step's spawn queue on enter (the exam watches the wave
  that the fever step started).
- `highlight_ui` also takes `_ability_buttons/<id>` (one ability key; the whole ability panel when
  the key is missing).
Demo AND action steps with a `focus` move the camera there on enter ("Close the valve!" used to
leave the camera where it was).

**Goal fix.** Step "Open the valve" needs the valve OPEN and `sim.blood.count() == 0`. It used to
need the valve closed, so a player who followed the card could never finish it.

**New steps** (ids as in the locale keys; final order S1..S20, S20A, S20B, S21..S32, S32A, S33,
S33B, S34A, S34, S35):
- S20A build `stem`. On enter the mast cell is left with 65% health and the gland with 70%
  (`_enter_wounded`), so the stem cell has real work. Membranes are not touched: they regrow alone.
- S20B demo: the stem cell mends both. Done when the stem cell has blood and both are at 90% or
  more (a defender that is gone counts as healed). wait_cap 26.
- S32A action `antibiotic`. On enter (`_enter_antibiotic`) the ability is taken off cooldown,
  glucose is topped up to cost + 30, the second gut is set to 60% infection and the first to 45%,
  so the step never depends on where the phages happened to go. The live line shows both guts:
  the one by the lymph node drops faster. Done when the antibiotic is on cooldown.
- S34A action `fever`: starts the exam wave (`_enter_exam`) and takes the fever off cooldown; an
  active fever is never touched. Done when the fever is active or on cooldown.
- S34 (exam) is now a demo without on_enter, with `keep_spawns` and wait_cap 34.

**What the texts may say about infection.** A fed lymph node steadily cleans organs inside its cure
radius (4 cells), the "Диагностика" panel has a "Промыть" key for one organ, and the antibiotic
cleans the blood and takes 60 points of infection off every organ. Never write that a lymph node
cannot clean organs.

**QA bot.** New hints `antibiotic` and `fever` (`sim.use_ability`). The bot also prints
`TUTBOT fed <key> connected=...` after every organ build step and fails the run
(`TUTBOT ACTION FAILED`) when that organ has no blood, or when the "open the valve" step is done
while the valve is still shut. Useful debug args: `--mode=tutorial --plancheck` (every organ that
needs blood prints connected=true; membranes need none), `--planupto=<key|all> --tutstep=N`.
