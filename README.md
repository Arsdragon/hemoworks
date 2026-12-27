# HEMOWORKS

**Вы управляете иммунной системой живого космического корабля.** Соедините сердце с лёгким и кишечником, чтобы запустить обмен веществ. Укрепите оборону у раны. Когда фаг проникнет в кровоток, придётся выбирать, какую ветвь перекрыть и какие органы временно оставить без питания.

![Главное меню HEMOWORKS](docs/visual-remake/menu.webp)

[Android и Linux](docs/visual-remake/README.md#android-и-linux) · [Все скриншоты и сборка](docs/visual-remake/README.md) · [Управление](#управление) · [Запуск из исходников](#запуск-и-сборка) · [English](#english)

| Кровообращение и оборона | Карта Носителя |
|---|---|
| ![Сердце и работающие органы](docs/visual-remake/game.webp) | ![Выбор отсека кампании](docs/visual-remake/campaign.webp) |

## Как попробовать карту отсека

Откройте **Новая игра → Чашка Петри → Два крыла → Начать практику**. В правом крыле осталась стволовая клетка без крови. Нажмите **T**, выберите «Кровоток» и нажмите **G**. На карте появится путь к сердцу. Сравните обычный сосуд и артерию клавишами **V** и **R**. Нажмите **Enter**, чтобы провести ветвь.

На телефоне нажмите **Карта → Кровоток → Проложить путь**, выберите тип сосуда и подтвердите постройку. Кнопка **Отменить** возвращает всю ветвь в течение 15 секунд игрового времени.

| Где прорывается инфекция | Как вернуть питание клетке |
|---|---|
| ![Угрозы в отсеке «Аллергия»](docs/visual-remake/tactical.webp) | ![План подключения стволовой клетки](docs/visual-remake/planner.webp) |

На «Янтарном рифе» можно потренироваться искать питание, на «Кольце» — восстанавливать кровоток за клапаном. У каждого поля свой слот сохранения. [Все три задания и управление картой](docs/visual-remake/README.md#практика-в-чашке-петри).

## Что есть в игре

- **Обучение, кампания и свободная игра.** На карте Носителя 7 основных и 4 побочных отсека. В каждом своё заболевание. Для свободной игры откройте бесконечную «Хроническую лихорадку» или песочницу «Чашка Петри».
- **Живая сеть.** Прокладывайте сосуды и артерии, следите за давлением, удаляйте токсины, перекрывайте клапаны при заражении. Ускорить оборону поможет лихорадка, очистить кровь — антибиотик.
- **15 органов и клеток.** Сердце, лёгкое, кишечник, печень, мембрана, тучная клетка, железа антител, лимфоузел, нервный узел, стволовая клетка и насосный узел. В геноме можно открыть макрофаг, комплемент, селезёнку и NK-клетку.
- **6 противников.** Споровый клещ, бурильщик, фаг, споровый мешок, Споровая Мать и опухоль.
- **Развитие.** За ДНК изучайте 19 генов в четырёх ветвях. Внутри боя выбирайте из 12 мутаций с преимуществами и побочными эффектами. В игре 18 достижений.
- **Иллюстрированный атлас.** В энциклопедии доступны 102 рисунка в девяти главах. Увеличивайте их и листайте внутри каждой главы.
- **Настройки.** Русский и английский языки, три уровня сложности, высокий контраст, уменьшение движения и помощь гомеостаза.

## Управление

**Сенсорный экран.** Нажмите **Постройки**, выберите карточку и коснитесь поля. Сосуды начинайте вести от сердца или подключённой ветви. Два пальца сдвигают и масштабируют поле. Нажмите **Снять**, затем коснитесь органа для осмотра. В правом верхнем углу откройте **☰ → Управление касаниями**.

![Панель выбора построек на сенсорном экране](docs/visual-remake/mobile.webp)

| Действие | Клавиши |
|---|---|
| Камера | WASD / стрелки, колесо — масштаб, средняя кнопка — перетаскивание |
| Карта отсека / возврат к сердцу | T / H или Home |
| На карте | Tab меняет режим, 1–4 переносят камеру к цели, колесо меняет масштаб, 0 возвращает общий вид |
| План подключения | G для выбранного органа без крови, V / R для сравнения, Enter для постройки, Esc для отмены |
| Сосуд / артерия / клапан | V / R / C, затем тянуть мышью. Щелчок по клапану без инструмента открывает или закрывает его |
| Органы | 1–9, 0 (1 лёгкое … 8 нервный узел, 9 стволовая клетка, 0 насос) |
| Способности | F — лихорадка, B — антибиотик |
| Удаление / пипетка | X / Q |
| Отменить постройку | Ctrl+Z (15 секунд, полный возврат) |
| Мембраны полосой | Shift + тянуть |
| Пауза / скорость | Пробел / кнопки ×1 ×2 ×3 |
| Эволюция | E, стрелки для выбора, Enter для применения |
| Справка по управлению | F1 |
| Меню / отмена | Esc |

## Запуск и сборка

Импортируйте `project.godot` в **Godot 4.7.2 Standard** и нажмите **F5**. Главная сцена лежит в `scenes/main.tscn`.
Для запуска из терминала поместите исполняемый файл Godot в `PATH` под именем `godot`.
Все команды выполняются из корня проекта.

```sh
godot --headless --path . --import
godot --path .
```

Для сборки Windows x86_64, Linux x86_64, Linux ARM64, Web и Android установите шаблоны экспорта этой же версии. APK собирает [отдельная команда](docs/visual-remake/README.md#сборка-apk).
Команды подготовки, упаковки ZIP и запуска Web есть в [инструкции по сборке](docs/visual-remake/README.md#сборка-игры).
В Windows также можно использовать `powershell -ExecutionPolicy Bypass -File tools/build.ps1`.

## Структура проекта

```
scripts/core/       loc.gd (Loc), defs.gd (Defs), game.gd (Game), audio.gd (Audio) — автозагрузки
scripts/simulation/ sim.gd, grid.gd, organ.gd, vessel_network.gd, blood_infection.gd,
                    map_gen.gd, enemy_manager.gd, wave_manager.gd, defense_system.gd
scripts/view/       map_view.gd + shaders/map.gdshader, organ_layer.gd, blood_view.gd, fx_layer.gd
scripts/world/      world.gd (корень сцены), camera_controller.gd, build_tool.gd, debug_shot.gd
                    practice_boards.gd (задания), supply_plan.gd (расчёт подключения)
scripts/ui/         ui_theme.gd, hud.gd, main_menu.gd, settings_panel.gd, tutorial.gd и др.
                    tactical_map.gd, tactical_scan.gd, tactical_chart.gd, supply_panel.gd
data/               organs.json, enemies.json, waves.json, mutations.json — баланс
                    practice.json — начальные поля и цели практики
locale/             core.json + по одному JSON на задачу/экран (ru/en)
scenes/             main.tscn (меню), world.tscn (игра)
shaders/            map.gdshader, menu_bg.gdshader, tactical_tissue.gdshader
assets/             спрайты, атлас, фоны, шрифты, музыка и звуки
tools/              qa.py, art_assets.py, package_game.py, build_android.py, build.ps1, gen_audio.py
export_presets.cfg  пресеты Windows Desktop, Linux, Linux ARM64, Web и Android
```

`world.gd` создаёт дочерние узлы в порядке отрисовки: MapView, OrganLayer, BloodView,
Enemies, Defense, Fx, BuildTool, Camera, Waves, HUD — и вызывает у каждого `setup(sim)`.

## Проверки (QA)

Для тестов нужен Python 3. Если Godot отсутствует в `PATH`, задайте полный путь к консольному исполняемому файлу в переменной окружения `GODOT`. Прогоны `qa.py` используют отдельный временный профиль.

```sh
python tools/art_assets.py    # контрольные суммы 165 игровых изображений
python tools/qa.py --quick    # все режимы, сохранения, переводы, 100 карт, бот-обучение
python tools/qa.py            # + все сложности и полный прогон кампании ботом
```

Отладочные аргументы (после `--`): `--mode=`, `--difficulty=`, `--seed=`, `--demo`, `--enemies`,
`--sim=`, `--report`, `--shot=PATH`, `--bot`, `--tutbot`, `--stress=N`, `--mapcheck=N`.

## Исходная графика и звук

[Таблица графики](tools/art-manifest.tsv) сопоставляет игровые файлы с оригиналами из `HEMOWORKS-Art-236.zip`.
[Инструкция по графике](docs/visual-remake/README.md#оригиналы-и-игровые-файлы) объясняет, как собрать изображения и проверить результат.
Готовые спрайты и иллюстрации уже входят в проект.

Старый [генератор моделей Blender](tools/blender/README.md) пишет в каталог игровых спрайтов.
Для экспериментов запустите его в отдельной копии проекта. Скрипт `python tools/gen_audio.py`
с зависимостью NumPy создаёт процедурные эффекты и звуковые циклы в `assets/audio/`.

## English

**HEMOWORKS** is a factory and tower defense game inside a living starship. Connect organs to a beating heart, keep oxygen and glucose flowing, and defend the vessel network from infection.

Open `project.godot` in **Godot 4.7.2 Standard** and press **F5**. All runtime art is included.
Choose English in Settings. Start with the tutorial, then pick a ward on the campaign map.
Open **Codex → Atlas** to explore 102 illustrations in nine chapters.

Try **New game → Petri dish → Twin Wings → Start practice**. Open the ward map with **T**, choose **Blood flow** and press **G** to plan a connection. Compare vessel and artery costs with **V** and **R**. Press **Enter** to build or **Esc** to cancel. In the ward map, **Tab** cycles through threats, blood flow and nutrients. Use **1–4** to jump to a target and **H** to return to the heart. Each practice layout has a separate save slot. Save from the pause menu, then select the same layout and choose **Resume**.

On Android 7 or later with OpenGL ES 3.0, install the preview APK and play in landscape. Tap **Build** to choose a tool, drag to draw vessels and use two fingers to pan and zoom. Tap **Deselect** before inspecting an organ. The pause menu includes a gesture guide. Linux builds support both x86-64 and ARM64.

Use **WASD** to move, the **mouse wheel** to zoom, **1–9, 0** for organs, **V** for vessels, **R** for arteries and **C** for valves. **Space** pauses, **E** opens evolution, the **arrow keys** select a mutation and **Enter** applies it. **F1** shows controls and **Esc** opens the menu or cancels a selection.

[Screen gallery and export commands](docs/visual-remake/README.md) · [Art manifest](tools/art-manifest.tsv) · [Credits](CREDITS.md)
