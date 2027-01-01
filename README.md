# HEMOWORKS

[Играть в браузере](https://hemoworks.mysticdough256.chatgpt.site/play/) · [Скачать игру](https://hemoworks.mysticdough256.chatgpt.site/) · [Файлы RC 3 и исходники](https://github.com/Arsdragon/hemoworks/releases/tag/v0.3.1-rc.3) · [Живой атлас](https://hemoworks.mysticdough256.chatgpt.site/models/) · [Что изменилось](docs/RC3.md)

**Вы управляете иммунной системой живого космического корабля.** Соедините сердце с лёгким и кишечником, чтобы запустить обмен веществ. Укрепите оборону у раны. Когда фаг проникнет в кровоток, придётся выбирать, какую ветвь перекрыть и какие органы временно оставить без питания.

![Два крыла и действующая сеть сосудов в игре](docs/visual-remake/wings.webp)

У каждого из 11 отсеков свой фон и оттенок ткани. Свет проходит по сосудам в такт пульсу. **End** или рамка возле сердца на мини-карте показывает всё поле. Повторное нажатие возвращает прежний ракурс. [Посмотреть все отсеки](docs/visual-remake/wards.md).

[Строительство на телефоне](docs/RC2.md#как-начать-стройку-с-телефона) · [Android и Linux](docs/visual-remake/README.md#android-и-linux) · [Все скриншоты и сборка](docs/visual-remake/README.md) · [Управление](#управление) · [Запуск из исходников](#запуск-и-сборка) · [English](#english)

| Кровообращение и оборона | Карта Носителя |
|---|---|
| ![Сердце и работающие органы](docs/visual-remake/game.webp) | ![Выбор отсека кампании](docs/visual-remake/campaign.webp) |

## Как рассмотреть работу органа

Выберите в бою сердце, лёгкое или клапан и нажмите **3D** в закреплённой карточке. Кнопка **Выделить** покажет сосуды, бронхи или створки сквозь полупрозрачную оболочку. Потяните ползунок, чтобы сравнить фазы движения. Бой ждёт, пока вы не вернётесь. В **Прогнозе волн** можно так же открыть противника по его портрету.

[![28 анимированных моделей из Blender](docs/visual-remake/models.jpg)](https://hemoworks.mysticdough256.chatgpt.site/models/)

[Открыть сердце в игре](https://hemoworks.mysticdough256.chatgpt.site/play/?lang=ru&model=heart) · [Сцена Blender](https://github.com/Arsdragon/hemoworks/releases/download/v0.3.1-rc.3/HEMOWORKS.blend) · [Все исходники моделей и автономный просмотрщик](https://github.com/Arsdragon/hemoworks/releases/download/v0.3.1-rc.3/HEMOWORKS-Blender.zip) · [Инструкция для Blender и MCP](tools/blender/living/README.md)

## Как вернуться в игру

В главном меню откройте **Сохранения**. Выберите партию по карте, времени и волне. Справа видны работающие ветви, органы, запасы и враги. Обучение помнит последний шаг, у каждого поля практики своя ячейка.

Чтобы перейти с компьютера на телефон, выберите **Скачать копию**. Передайте файл JSON на телефон, откройте **Сохранения → Открыть файл** и проверьте карту. Нажмите **Играть**, затем сохранитесь в меню паузы. [Что переносится и как восстановить партию](docs/RC2.md).

![Список сохранений и схема кровотока выбранной партии](docs/visual-remake/saves.webp)

## Как попробовать карту отсека

Откройте **Новая игра → Чашка Петри → Два крыла → Начать практику**. В правом крыле осталась стволовая клетка без крови. Нажмите **T**, выберите «Кровоток» и нажмите **G**. На карте появится путь к сердцу. Сравните обычный сосуд и артерию клавишами **V** и **R**. Нажмите **Enter**, чтобы провести ветвь.

На телефоне нажмите **Карта → Кровоток → Проложить путь**, выберите тип сосуда и подтвердите постройку. Кнопка **Отменить** возвращает всю ветвь в течение 15 секунд игрового времени.

| Где прорывается инфекция | Как вернуть питание клетке |
|---|---|
| ![Угрозы в отсеке «Простуда»](docs/visual-remake/tactical.webp) | ![План подключения стволовой клетки](docs/visual-remake/planner.webp) |

На «Янтарном рифе» можно потренироваться искать питание, на «Кольце» — восстанавливать кровоток за клапаном. У каждого поля свой слот сохранения. [Все три задания и управление картой](docs/visual-remake/README.md#практика-в-чашке-петри).

## Как подготовиться к атаке

На карте кампании выберите отсек и нажмите **M**. На вкладке «Раны» посмотрите, откуда придёт первая волна. На вкладке «Питание» найдите место для кишечника. В открытых отсеках можно перейти к тренировке и вызвать волну, когда оборона готова. У каждой тренировки отдельное сохранение.

В бою нажмите **F2**, чтобы увидеть состав ближайших волн. Если последняя волна закончилась, а в отсеке всё ещё держится споровый мешок, перейдите к нему прямо из прогноза. В обучении **F2** открывает памятку из 40 шагов.

| План отсека | Состав волн |
|---|---|
| ![Расположение питательных клеток до старта](docs/visual-remake/survey.webp) | ![Прогноз атаки Споровой Матери](docs/visual-remake/forecast.webp) |

## Что есть в игре

- **Обучение, кампания и свободная игра.** На карте Носителя 7 основных и 4 побочных отсека. В каждом своё заболевание. Для свободной игры откройте бесконечную «Хроническую лихорадку» или песочницу «Чашка Петри».
- **Живая сеть.** Прокладывайте сосуды и артерии, следите за давлением, удаляйте токсины, перекрывайте клапаны при заражении. Ускорить оборону поможет лихорадка, очистить кровь — антибиотик.
- **15 органов и клеток.** Сердце, лёгкое, кишечник, печень, мембрана, тучная клетка, железа антител, лимфоузел, нервный узел, стволовая клетка и насосный узел. В геноме можно открыть макрофаг, комплемент, селезёнку и NK-клетку.
- **6 противников.** Споровый клещ, бурильщик, фаг, споровый мешок, Споровая Мать и опухоль.
- **Развитие.** За ДНК изучайте 19 генов в четырёх ветвях. Внутри боя выбирайте из 12 мутаций с преимуществами и побочными эффектами. В игре 18 достижений.
- **Лаборатория 3D.** В энциклопедии откройте живую модель, разверните её и посмотрите, как движутся отдельные части. Для игры на поле используются кадры тех же анимаций.
- **Иллюстрированный атлас.** В энциклопедии 236 рисунков в 20 главах. Ищите по названию, главе или номеру. Нажмите на рисунок, чтобы рассмотреть детали.
- **Настройки.** Русский и английский языки, три уровня сложности, высокий контраст, уменьшение движения и помощь гомеостаза.

## Управление

**Сенсорный экран.** На Android включите системный автоповорот. Играть можно вертикально, горизонтально и в обоих перевёрнутых положениях. При повороте сбрасывается только незаконченный жест. Инструмент остаётся выбранным.

Нажмите **Постройки**, выберите карточку и коснитесь поля. Сосуды начинайте вести от сердца или подключённой ветви. Задержите палец на поле, чтобы рассмотреть клетку под лупой и проверить цену. Отпустите палец, чтобы построить. Два пальца сдвигают и масштабируют поле. Нажмите **Снять**, затем коснитесь органа для осмотра. В правом верхнем углу откройте **☰ → Управление касаниями**.

![Панель выбора построек на сенсорном экране](docs/visual-remake/mobile.webp)

| Действие | Клавиши |
|---|---|
| Камера | WASD / стрелки, колесо — масштаб, средняя кнопка — перетаскивание |
| Карта отсека / возврат к сердцу | T / H или Home |
| Весь отсек / вернуться к прежнему ракурсу в бою | End |
| Разведка на экране кампании | M |
| Прогноз волн / памятка в обучении | F2 |
| Модель в энциклопедии или первом ряду прогноза | M |
| В лаборатории | ← / → для смены модели, F для выделения деталей, пробел для паузы, T для вида сверху, 0 для сброса ракурса |
| Поиск в атласе | Ctrl+F |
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
                    rehearsals.json — цели тренировок на 11 картах кампании
locale/             core.json + по одному JSON на задачу/экран (ru/en)
scenes/             main.tscn (меню), world.tscn (игра)
shaders/            map.gdshader, menu_bg.gdshader, tactical_tissue.gdshader
assets/             спрайты, атлас, фоны, шрифты, музыка и звуки
assets/models/      28 анимированных GLB для лаборатории
assets/sculpt/      виды сверху и листы анимации для боя
tools/blender/      сцены, материалы, анимация и экспорт через MCP
tools/              qa.py, art_assets.py, package_game.py, build_android.py, build.ps1, gen_audio.py
export_presets.cfg  пресеты Windows Desktop, Linux, Linux ARM64, Web и Android
```

`world.gd` создаёт дочерние узлы в порядке отрисовки: MapView, OrganLayer, BloodView,
Enemies, Defense, Fx, BuildTool, Camera, Waves, HUD — и вызывает у каждого `setup(sim)`.

## Проверки (QA)

Для тестов нужен Python 3. Если Godot отсутствует в `PATH`, задайте полный путь к консольному исполняемому файлу в переменной окружения `GODOT`. Прогоны `qa.py` используют отдельный временный профиль.

```sh
python tools/art_assets.py    # контрольные суммы 535 игровых изображений
python tools/qa.py --quick    # все режимы, сохранения, переводы, 100 карт, бот-обучение
python tools/qa.py            # + все сложности и полный прогон кампании ботом
```

Отладочные аргументы (после `--`): `--mode=`, `--difficulty=`, `--seed=`, `--demo`, `--enemies`,
`--sim=`, `--report`, `--shot=PATH`, `--bot`, `--tutbot`, `--stress=N`, `--mapcheck=N`.

Дополнительные проверки и условия прогона описаны в [отчёте RC 3](docs/qa/RC3.md). Для подготовки материалов Steamworks есть [отдельная инструкция](docs/steam/steam_checklist.md). Публичные сборки запускаются автономно, без Steam. Исходники [сайта загрузки](site/README.md) включены в репозиторий.

## Звуки игры

В лаборатории нажмите **Слушать** или **S**, чтобы услышать выбранный образец. На поле слышны пульс, щелчки створок, шаги и атаки. В **Настройках** можно отключить шум течения отдельно от эффектов. Послушайте [30 секунд игры без музыки](https://hemoworks.mysticdough256.chatgpt.site/#sound) или скачайте [исходные записи и готовые эффекты](https://github.com/Arsdragon/hemoworks/releases/download/v0.3.1-rc.3/HEMOWORKS-Sound.zip).

## Исходная графика и звук

[Таблица графики](tools/art-manifest.tsv) сопоставляет игровые файлы с оригиналами из `HEMOWORKS-Art-236.zip`.
[Инструкция по графике](docs/visual-remake/README.md#оригиналы-и-игровые-файлы) объясняет, как собрать изображения и проверить результат.
Готовые спрайты и иллюстрации уже входят в проект.

Старый [генератор моделей Blender](tools/blender/README.md) пишет в каталог игровых спрайтов.
Для экспериментов запустите его в отдельной копии проекта. Скрипт `python tools/gen_audio.py`
с зависимостью NumPy сохраняет прежние процедурные эффекты и оставляет файлы Sound нетронутыми. [Повторить монтаж](tools/sound/README.md).

## English

[Play in your browser](https://hemoworks.mysticdough256.chatgpt.site/play/?lang=en) · [Download](https://hemoworks.mysticdough256.chatgpt.site/en/) · [3D lab](https://hemoworks.mysticdough256.chatgpt.site/en/models/) · [Files and source code](https://github.com/Arsdragon/hemoworks/releases/tag/v0.3.1-rc.3)

**HEMOWORKS** is a factory and tower defense game inside a living starship. Connect organs to a beating heart, keep oxygen and glucose flowing, and defend the vessel network from infection.

Open `project.godot` in **Godot 4.7.2 Standard** and press **F5**. All runtime art is included.
Choose English in Settings. Start with the tutorial, then pick a ward on the campaign map.
Open **Codex → Atlas** to explore 236 illustrations in 20 chapters. Press **Ctrl+F** to search by name, chapter or plate number.

Open **Saved games** for a map preview and a choice of checkpoints. Select **Export a copy** to move one run to another device. Choose **Saved games → Open file**, check the preview and press **Play**. Save in the pause menu to keep it. Campaign wards must be unlocked on the destination device. Your profile, DNA and achievements stay on the original device.

Press **M** on the campaign map to survey wounds and nutrients. Each unlocked ward has a practice mode with a separate save. In combat, **F2** shows the wave forecast. During the tutorial it opens a handbook with all 40 steps. Select a vessel with no tool equipped to preview its load after an artery upgrade.

Select an organ or a vessel in battle and tap **3D**. You can also select an enemy portrait in the wave forecast. Rotate with one finger. Use two fingers to zoom and pan. The **Isolate** control reveals the moving structures beneath the outer surface. [Open a phage](https://hemoworks.mysticdough256.chatgpt.site/en/models/?model=phage) or [download the Blender files](https://github.com/Arsdragon/hemoworks/releases/download/v0.3.1-rc.3/HEMOWORKS-Blender.zip).

Press **Listen** or **S** in the lab to hear each model. **Mute the current** in Settings turns off only the ambient flow. [Listen to the sound reel](https://hemoworks.mysticdough256.chatgpt.site/en/#sound) · [Download the Sound pack](https://github.com/Arsdragon/hemoworks/releases/download/v0.3.1-rc.3/HEMOWORKS-Sound.zip).

Try **New game → Petri dish → Twin Wings → Start practice**. Open the ward map with **T**, choose **Blood flow** and press **G** to plan a connection. Compare vessel and artery costs with **V** and **R**. Press **Enter** to build or **Esc** to cancel. In the ward map, **Tab** cycles through threats, blood flow and nutrients. Use **1–4** to jump to a target and **H** to return to the heart. Each practice layout has a separate save slot. Save from the pause menu, then select the same layout and choose **Resume**.

On a blank map, tap the organ or vessel in the objective bar to select it. Tap the map separately to place it. The next hint follows your connections even while paused.

On Android 7 or later with OpenGL ES 3.0, install the APK over the previous preview to keep local saves. Enable system auto-rotate to play in either portrait or landscape orientation. Rotating cancels an unfinished gesture and keeps your tool selected. Tap **Build** to choose a tool, drag to draw vessels and use two fingers to pan and zoom. Hold over a tile to see the magnifier and price. Tap **Deselect** before inspecting an organ. The pause menu includes a gesture guide. Linux builds support both x86-64 and ARM64.

Each of the 11 wards has its own painted scenery, tissue palette and coral fringe. In battle press **End** or tap the frame beside the minimap heart for an overview. Repeat to return to the same position and zoom.

Use **WASD** to move, the **mouse wheel** to zoom, **1–9, 0** for organs, **V** for vessels, **R** for arteries and **C** for valves. **Space** pauses, **E** opens evolution, the **arrow keys** select a mutation and **Enter** applies it. **F1** shows controls and **Esc** opens the menu or cancels a selection.

[Screen gallery and export commands](docs/visual-remake/README.md) · [Art manifest](tools/art-manifest.tsv) · [Credits](CREDITS.md)
