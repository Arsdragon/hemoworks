# HEMOWORKS

**HEMOWORKS** — двумерная фабрика-«башенная защита» на сетке, в которой вы управляете
иммунной системой живого космического корабля Носителя. Вместо конвейеров вы прокладываете
**кровеносные сосуды** от сердца к органам, кормите их глюкозой и кислородом и защищаете
от инфекции: патогены атакуют органы, могут плыть по вашим же сосудам и заражать кровь.
Стиль — мягкий пастельный «биолюминесцентный коралловый риф»: округлые формы, без крови
и расчленёнки. Движок — **Godot 4.7.2**, GDScript, рендерер Compatibility, сетка 72×56
клеток по 32 px.

## Что есть в игре

- **Режимы:** обучение (21+ шагов «поставь → смотри», к концу — укреплённая база), кампания из
  20 волн с боссом Споровой Матерью, бесконечная «Хроническая лихорадка» (рекорд сохраняется),
  песочница «Чашка Петри».
- **Сложность:** лёгкая / нормальная / сложная (выбор в «Новой игре»).
- **Кампания-болезни:** 7 отсеков Носителя, у каждого своя болезнь со своим правилом (простуда, бактериемия, отравление, лёгкие курильщика, диабет, атеросклероз, аритмия). За победы — ДНК.
- **Геном:** 19 генов в 4 ветках за ДНК — усиления, стартовые бонусы, III уровень органов и 4 новые клетки (макрофаг, комплемент, селезёнка, NK-клетка).
- **Уровни органов:** любой орган улучшается в бою до II (и III с геном «Зрелость клеток»).
- **Органы (11):** сердце, лёгкое, кишечник, печень, мембрана, тучная клетка, железа антител,
  лимфоузел, нервный узел, стволовая клетка (ремонт), насосный узел (подкачка давления).
- **Способности:** лихорадка (F) — временный рывок обороны ценой износа органов; антибиотик (B) —
  мгновенная чистка крови.
- **Враги:** споровый клещ, бурильщик, фаг (ныряет в сосуды), споровый мешок (прорастает в
  ткани), босс Споровая Мать.
- **Системы:** давление и пропускная способность сосудов, разрывы, клапаны, заражение крови,
  плесень ткани, кислород/глюкоза/токсины, 12 мутаций-компромиссов, 12 достижений.
- **Три биома** (Лёгочный риф, Мятная лагуна, Персиковые дюны) — по зерну карты.
- **Доступность:** меньше движения, высокий контраст, помощь гомеостаза (автопульс), RU/EN.

## Управление

| Действие | Клавиши |
|---|---|
| Камера | WASD / стрелки, колесо — масштаб, средняя кнопка — перетаскивание |
| Сосуд / артерия / клапан | V / R / C (тянуть мышью; щелчок по клапану — открыть/закрыть) |
| Органы | 1–9, 0 (1 лёгкое … 8 нервный узел, 9 стволовая клетка, 0 насос) |
| Способности | F — лихорадка, B — антибиотик |
| Удаление / пипетка | X / Q |
| Отменить постройку | Ctrl+Z (15 секунд, полный возврат) |
| Мембраны полосой | Shift + тянуть |
| Пауза / скорость | Пробел / кнопки ×1 ×2 ×3 |
| Эволюция | E |
| Справка по управлению | F1 |
| Меню / отмена | Esc |

## Как запустить из редактора

1. Установите Godot 4.7.2 (Standard, не .NET).
2. Откройте `project.godot` в редакторе и нажмите **F5** (главная сцена — `scenes/main.tscn`).
3. Либо из консоли:

```powershell
& "C:\Users\Пользователь\tools\godot\Godot_v4.7.2-stable_win64_console.exe" --path .
```

Для отладочного прогона без окна есть аргументы после `--`:

```powershell
& "C:\Users\Пользователь\tools\godot\Godot_v4.7.2-stable_win64_console.exe" --headless --path . -- --demo --enemies --sim=30 --frames=30 --report
```

`--demo` строит демо-базу, `--sim=SECONDS` ускоряет симуляцию, `--report` печатает
показатели жизнедеятельности.

## Сборка Windows

Требуются установленные шаблоны экспорта Godot 4.7.2 (папка
`%APPDATA%\Godot\export_templates\4.7.2.stable`).

```powershell
powershell -ExecutionPolicy Bypass -File tools/build.ps1
```

Скрипт импортирует ресурсы, собирает релизный пресет **Windows Desktop** из
`export_presets.cfg` и печатает размер результата. Готовый файл:

```
build/windows/HEMOWORKS.exe
```

PCK встроен в exe, архитектура x86_64, кодовая подпись отключена. JSON-файлы из
`data/` и `locale/` читаются через `FileAccess` во время работы, поэтому они включены
в сборку фильтром `include_filter`. Если добавите новые JSON в эти папки, они попадут
в пакет автоматически; не удаляйте этот фильтр из пресета.

Дополнительные параметры скрипта: `-DebugBuild` (debug-экспорт), `-Godot <путь>`,
`-Preset <имя>`, `-OutExe <путь>`. При любой ошибке скрипт завершается с ненулевым кодом.

Проверка собранного exe (релизная сборка — GUI-приложение, поэтому PowerShell
запускает её асинхронно; `-Wait` и перенаправление вывода обязательны):

```powershell
$report = "build\windows\report.txt"
Start-Process -Wait -NoNewWindow -FilePath "build\windows\HEMOWORKS.exe" `
  -ArgumentList '--headless','--','--demo','--sim=10','--frames=20','--report' `
  -RedirectStandardOutput $report
Get-Content $report | Select-String "REPORT"
```

В выводе должна быть строка `REPORT ... organs=N` с `N > 1` — это значит, что данные
из `data/*.json` найдены внутри пакета.

## Структура проекта

```
scripts/core/       loc.gd (Loc), defs.gd (Defs), game.gd (Game), audio.gd (Audio) — автозагрузки
scripts/simulation/ sim.gd, grid.gd, organ.gd, vessel_network.gd, blood_infection.gd,
                    map_gen.gd, enemy_manager.gd, wave_manager.gd, defense_system.gd
scripts/view/       map_view.gd + shaders/map.gdshader, organ_layer.gd, blood_view.gd, fx_layer.gd
scripts/world/      world.gd (корень сцены), camera_controller.gd, build_tool.gd, debug_shot.gd
scripts/ui/         ui_theme.gd, hud.gd, main_menu.gd, settings_panel.gd, tutorial.gd и др.
data/               organs.json, enemies.json, waves.json, mutations.json — баланс
locale/             core.json + по одному JSON на задачу/экран (ru/en)
scenes/             main.tscn (меню), world.tscn (игра)
shaders/            map.gdshader, menu_bg.gdshader
assets/             спрайты и сгенерированное аудио
tools/              build.ps1, gen_audio.py, blender/make_sprites.py
export_presets.cfg  пресет экспорта Windows Desktop
```

`world.gd` создаёт дочерние узлы в порядке отрисовки: MapView, OrganLayer, BloodView,
Enemies, Defense, Fx, BuildTool, Camera, Waves, HUD — и вызывает у каждого `setup(sim)`.

## Проверки (QA)

```powershell
python tools/qa.py --quick    # все режимы, сохранения, переводы, 100 карт, бот-обучение
python tools/qa.py            # + все сложности и полный прогон кампании ботом
```

Отладочные аргументы (после `--`): `--mode=`, `--difficulty=`, `--seed=`, `--demo`, `--enemies`,
`--sim=`, `--report`, `--shot=PATH`, `--bot`, `--tutbot`, `--stress=N`, `--mapcheck=N`.

## Регенерация ассетов

**Аудио** (нужен Python 3 с numpy; синтез детерминированный, без сэмплов):

```powershell
python tools/gen_audio.py
```

Результат — WAV-файлы в `assets/audio/` (эффекты 44.1 кГц и два 64-секундных
бесшовных музыкальных цикла 22.05 кГц).

**Спрайты** (Blender 5.0, headless-рендер 256×256 PNG с прозрачностью):

```powershell
& "C:\Users\Пользователь\AppData\Local\Programs\Blender 3D\blender.exe" -b --factory-startup -P tools/blender/make_sprites.py -- all
```

Можно перечислить только нужные модели: `-- heart lung phage`. Подробности —
в `tools/blender/README.md`. Контактный лист: `python tools/blender/contact_sheet.py`.

## English

**HEMOWORKS** is a 2D grid-based factory/tower-defense game about the immune system of a
living space host. You route blood vessels from the heart to organs, feed them glucose and
oxygen, and fight infection: pathogens attack organs and can travel along your own vessels.
The art is a soft pastel "bioluminescent coral reef" with rounded shapes and no gore.
Built with Godot 4.7.2 (GDScript, Compatibility renderer, 72×56 grid of 32 px cells).

Open `project.godot` in Godot 4.7.2 and press **F5** (main scene `scenes/main.tscn`), or run
the project from the command line with `--path .`.

Build the Windows release with:

```powershell
powershell -ExecutionPolicy Bypass -File tools/build.ps1
```

The executable is written to `build/windows/HEMOWORKS.exe` with an embedded PCK and the
`data/` and `locale/` JSON files packed in. The release build is a GUI application, so
PowerShell does not wait for it by default; capture its output like this:

```powershell
$report = "build\windows\report.txt"
Start-Process -Wait -NoNewWindow -FilePath "build\windows\HEMOWORKS.exe" `
  -ArgumentList '--headless','--','--demo','--sim=10','--frames=20','--report' `
  -RedirectStandardOutput $report
Get-Content $report | Select-String "REPORT"
```

The output must contain a `REPORT ... organs=N` line with `N > 1`.

Controls: **WASD/arrows** pan, **mouse wheel** zoom, **middle drag** pan the map, **1–8**
place organs, **V** vessel, **R** artery, **C** valve, **X** remove, **Q** pipette,
**Space** pause, **E** evolution, **Esc** menu/deselect.

Regenerate procedural audio with `python tools/gen_audio.py` and sprites with
`tools/blender/make_sprites.py` (see `tools/blender/README.md`).
