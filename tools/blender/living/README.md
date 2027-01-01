# HEMOWORKS · Живой атлас / Living Atlas

[Посмотреть в браузере](https://hemoworks.mysticdough256.chatgpt.site/models/) · [Сцена Blender](https://github.com/Arsdragon/hemoworks/releases/download/v0.3.1-rc.3/HEMOWORKS.blend) · [Полный архив](https://github.com/Arsdragon/hemoworks/releases/download/v0.3.1-rc.3/HEMOWORKS-Blender.zip) · [Ролик · 18 с](https://hemoworks.mysticdough256.chatgpt.site/models/Living-Atlas.mp4) · [English](#english)

## С чего начать

1. Откройте `HEMOWORKS.blend` в Blender 4.3.2 или новее. Нажмите пробел, чтобы увидеть все 28 образцов в движении. Цифровая клавиша 0 переключает вид камеры. F12 запускает рендер в Cycles. Автозапуск скриптов для просмотра и рендера не нужен.
2. Для своей сцены откройте Asset Browser и выберите **Current File**. Внутри общего файла у каждого образца своя коллекция с миниатюрой и метками. Можно также добавить каталог с этим файлом в **Preferences → File Paths → Asset Libraries**. Для редактирования геометрии выбирайте **Append** и отключите **Instance Collections** либо откройте файл из `Blender/`.
3. В полной распакованной версии откройте `Viewer/RU.html` двойным щелчком. Модель вращается за пальцем или мышью. Кнопка **Выделить** показывает внутренние детали. **Слушать** или S включает звук выбранного образца. Клавиши запятой и точки сдвигают время на один кадр. Для просмотра в 3D нужен WebGL 2. Сцены, модели и изображения доступны локально. Переход на сайт игры требует интернета.

Сравните кадры 1 и 37 у клапана. Створки сходятся в центре, а нити меняют натяжение. У сердца две независимые фазы сокращения. У бурильщика есть дополнительная ось вращения с отдельной анимацией. Это игровые образы фантастического организма.

## Файлы полного архива

| Путь | Содержимое |
| --- | --- |
| `HEMOWORKS.blend` и `Atlas.png` | Общая сцена и её рендер 3400 × 2312 |
| `Living-Atlas.blend`, `Living-Atlas.wav` и `Living-Atlas.mp4` | Сцена и готовый ролик, 18 секунд, 1280 × 720, 24 кадра/с |
| `assets/fonts/` | Встроенный в титры шрифт Onest и его лицензия |
| `Blender/` | 28 редактируемых сцен со светом, четырьмя камерами и циклическим движением при 24 кадрах/с |
| `GLB/` | 28 облегчённых файлов glTF 2.0 с цветами вершин и анимацией `Life` |
| `Portrait/` | 28 прозрачных портретов 896 × 896 |
| `Field/` | 28 видов сверху 512 × 512 и закрытый клапан `valve_shut.png` |
| `Motion/` | 24 листа анимации по 16 поз в порядке чтения, 4 × 4 кадра на один цикл |
| `Viewer/` | Русский и английский просмотрщики для работы без сервера |
| `tools/blender/` | Исходники генератора, локального сервера MCP и клиента |
| `SHA256SUMS.txt` | Контрольные суммы всех остальных файлов архива |

В сценах `00 • Controls` содержит корневой объект. Форму задают ключи в **Object Data Properties → Shape Keys**. Их общая анимация доступна в **Graph Editor**. Начальный кадр каждого цикла равен 1. Последний ключ совпадает с начальной позой и стоит за концом диапазона воспроизведения. Вершины хранят цвет `Pigment`. Для режима выделения экспортер отмечает материалы суффиксом `_study` по именам деталей из `catalogue.py`. Если переименуете детали в Blender, обновите и этот список.

## Повторная сборка через MCP

Команды выполняются из корня распакованного архива или репозитория в отдельной среде Python 3.11+. Понадобится Blender с Cycles. Мы проверяли официальную сборку 4.3.2 с Open Image Denoise. Python самого Blender уже содержит NumPy. Для компоновки листов анимации нужен ImageMagick 7 с командой `magick` в PATH. Для просмотра готовых файлов устанавливать Python или MCP не требуется.

```sh
python3 -m pip install "mcp==1.29.0"
python3 -B tools/blender/living/client.py
python3 -B tools/blender/living/rebuild.py heart valve
```

Первый запуск клиента показывает версию Blender, доступные инструменты и имена моделей. Следующая команда создаёт только две сцены, проверяет их, сохраняет GLB и рендеры. Путь вывода по умолчанию — `build/models/studio/`. Перед повторным запуском сохраните копию ручных правок. Параметр `--from-masters` сохраняет существующие индивидуальные сцены и пересобирает производные файлы. Скопируйте нужные `.blend` из `Blender/` в папку вывода перед запуском. Полная сборка обновляет и общую сцену.

```sh
python3 -B tools/blender/living/rebuild.py --from-masters heart
python3 -B tools/blender/living/rebuild.py --release --dry-run
python3 -B tools/blender/living/rebuild.py --release
python3 -B tools/blender/living/rebuild.py --release --audit
```

- `BLENDER` задаёт путь к исполняемому файлу, если команда `blender` отсутствует в PATH. `HEMOWORKS_MODEL_HOME` заменяет `build/models`. `BLENDER_THREADS` задаёт от 1 до 32 потоков, по умолчанию 2. В PowerShell используйте `$env:BLENDER = 'C:\…\blender.exe'` и `py` вместо `python3`.
- Для внешнего MCP-клиента выберите транспорт **stdio**, команду Python из той же среды и два аргумента `-B` и абсолютный путь к `tools/blender/living/server.py`. Укажите переменные в настройках клиента. Сервер запускает отдельные процессы Blender с отключённым автозапуском. Входящие соединения и произвольный код ему не нужны.
- Каждый вызов рендера использует процессор. Сначала можно посмотреть один маленький кадр из уже созданного файла. Пример для оболочки Bash приведён ниже.

```sh
python3 -B tools/blender/living/client.py render_models '{"models":["heart"],"view":"side","size":320,"samples":8}'
```

### Ролик

Откройте `Living-Atlas.blend` и перейдите на кадр 1, 73, 145, 217, 289 или 361. У каждого образца свой поворотный столик и два графика деформации. Тонкая вертикальная черта указывает текущий кадр. Номер на табло совпадает с местом на общем стенде. В сцену встроены шрифт и стереодорожка Sound. Для монтажа звука откройте Video Sequencer.

Для сборки из шести исходных сцен поместите файлы `heart.blend`, `lung.blend`, `valve.blend`, `driller.blend`, `phage.blend` и `mite_split.blend` в `build/models/studio/`. Добавьте туда `Living-Atlas.wav` из архива Blender или [набора звуков](https://github.com/Arsdragon/hemoworks/releases/download/v0.3.1-rc.3/HEMOWORKS-Sound.zip). Запустите `python3 -B tools/blender/living/film.py`. Команда перезапишет сцену ролика в этой папке, отрисует 432 кадра через MCP и соберёт видео со звуком с помощью FFmpeg и ffprobe. Рендер на процессоре может занять несколько часов. Для повторного рендера после ручной правки положите туда изменённую `Living-Atlas.blend` и добавьте `--from-scene`. Режим `--audit` проверяет монтаж без рендера, `--encode-only` собирает видео из готовых кадров.

### Установка в игру

Для переноса всей серии в **исходники игры** из корня репозитория выполните команды ниже. Шаг `--install` перезаписывает 28 игровых GLB, 29 портретов для поля и 24 листа анимации. Пропустите его для простой сверки файлов. Упаковщик берёт тексты и просмотрщик из проекта, для создания миниатюр требуется ImageMagick 7.

```sh
python3 -B tools/blender/living/package_models.py build/models/studio --install
godot --headless --path . --import
HEMOWORKS_QA=1 XDG_DATA_HOME="$(mktemp -d)" godot --headless --path . --fixed-fps 30 --script res://tools/models_test.gd -- --touch
python3 -B tools/blender/living/package_models.py build/models/studio --dest build/distribution
```

## English

Open `HEMOWORKS.blend` in Blender 4.3.2 or later. Play the timeline with Space, tap Numpad 0 for the camera and press F12 for a Cycles render. **Asset Browser → Current File** lists 28 animated collection assets. To edit an individual specimen, open it in `Blender/` or append its collection without instancing. Each scene includes four cameras and a 24 fps loop. Inspect the `Pigment` vertex colours and the two shape keys. Compare valve frames 1 and 37. The drill has a separate rotating drive. The designs portray a fictional organism.

Extract the whole ZIP before opening `Viewer/EN.html`. The offline viewer loads local assets and supports touch, rotation, zoom, isolating parts and scrubbing through a cycle. Press S to hear the individual specimen and use comma or period for single frames. WebGL 2 enables 3D. A web connection is needed only for following links to the game website. `GLB/` contains 28 lightweight animated models, `Portrait/` the 896 px renders, `Field/` the 512 px top views plus a closed valve, `Motion/` the 24 animation sheets of 4 × 4 poses each and `Atlas.png` the full 3400 px gallery. Run `sha256sum -c SHA256SUMS.txt` in the extracted folder to verify the contents.

The commands above use Python 3.11+, MCP 1.29.0, ImageMagick 7 for the sheets and Blender 4.3.2 with Cycles. Set `BLENDER` to the executable if needed. Configure an MCP client with stdio, your Python executable and the arguments `-B` and the absolute path to `tools/blender/living/server.py`. The worker starts a separate Blender process with script auto-execution disabled. It exposes only named operations. Set `HEMOWORKS_MODEL_HOME` to change the output root and `BLENDER_THREADS` to adjust CPU usage.

Run `rebuild.py heart valve` for those two specimens or `--release` for the full gallery. Back up hand edits before generating. To reuse edits, place individual scenes under `build/models/studio/` and pass `--from-masters`. Use `--audit` for read-only inspection or `--dry-run` to print the job list. Each selected study is checked for geometry, framing, motion and loop continuity. Material names ending in `_study` flag the structures isolated by the game and viewer. Keep `catalogue.py` in sync with renamed parts. Only the game checkout includes the Godot installer and release packager. See `CREDITS.md` for credits and `Viewer/` for font licences.

### The film

`Living-Atlas.blend` contains six shots, starting on frames 1, 73, 145, 217, 289 and 361. The graphs show both shape weights and the vertical cursor tracks time. Specimen numbers match the gallery. The scene includes the Sound stereo mix and a packed Onest font. The 18-second film is also included as `Living-Atlas.mp4`. After rebuilding the six masters in `build/models/studio/`, copy `Living-Atlas.wav` to the same folder and run `python3 -B tools/blender/living/film.py` to recreate the timeline, render the 432 frames and encode with FFmpeg and ffprobe. To preserve edits to the timeline, place it in the same folder and pass `--from-scene`. Use `--audit` to check the scene or `--encode-only` to use the existing PNGs.
