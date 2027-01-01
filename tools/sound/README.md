# HEMOWORKS · Звуки Носителя / Sound

[Послушать фрагмент](https://hemoworks.mysticdough256.chatgpt.site/#sound) · [Архив звуков](https://github.com/Arsdragon/hemoworks/releases/download/v0.3.1-rc.3/HEMOWORKS-Sound.zip) · [Лаборатория](https://hemoworks.mysticdough256.chatgpt.site/models/) · [English](#english)

## Послушать

Откройте **HEMOWORKS-Sound.wav** или его копию MP3 из архива. В первые 18 секунд по очереди звучат сердце, лёгкое, клапан, бурильщик, фаг и делящийся клещ. Затем слышны строительство сосудов, подключение органа, атаки и Споровая Мать. В записи нет музыки.

В игре выберите **Энциклопедия → Модель 3D → Слушать**. Клавиша S управляет звуком образца. Можно переключать модели и ставить их на паузу. При перемотке звук останавливается. **Настройки → Звуковые эффекты** меняют громкость игрового звука. **Отключить шум течения** убирает фоновый поток жидкости на уровнях. Пульс и уведомления остаются слышны.

## Что лежит в архиве

| Путь | Содержимое |
| --- | --- |
| `Game/*.wav` | 67 файлов для игровых событий, включая варианты и основные файлы групп. Моно PCM 16 бит, 44,1 кГц |
| `Game/lab/` | 28 циклов для образцов, моно 24 кГц. На кадр Blender приходится ровно 1000 отсчётов |
| `Current.wav`, `Game/current.ogg` | 24 секунды стереофона. Исходная запись длиной 28 секунд замыкается четырёхсекундным переходом |
| `Living-Atlas.wav` и `.mp3` | Дорожка ролика Blender, 18 секунд |
| `MP3/` | Копии игровых файлов для прослушивания. Для точных петель используйте WAV |
| `Takes/` | Шесть исходных стереозаписей OpenAI Sound, PCM 16 бит, 48 кГц |
| `tools/sound/mix.py` | Точки монтажа, фильтрация, скорость слоёв, уровни, стереопанорама и сборка |
| `SHA256SUMS.txt` | Проверка содержимого распакованного архива |

В группах с вариантами движок выбирает файлы с числовым суффиксом и избегает двух одинаковых подряд. Файл без суффикса совпадает с первым вариантом и служит запасным. Сцены лаборатории воспроизводят по одному циклу. Игровая модель задаёт положение всех источников во время боя.

## Повторить монтаж

В отдельной среде установите Python 3.11 или новее, NumPy, SciPy и FFmpeg с libvorbis и libmp3lame. Из корня распакованного комплекта выполните команды ниже. Папка результата должна быть пустой.

```sh
python3 -m pip install numpy scipy
python3 -B tools/sound/mix.py --takes Takes --out export
```

В репозитории путь к `Takes` можно заменить на абсолютный. Параметр `--install` перезапишет только подготовленные звуковые файлы в `assets/audio/`. После этого выполните `godot --headless --path . --import` и `python3 -B tools/sound/verify.py`. Вторая команда сверяет форму сигнала, длительность петель, анимации и параметры импорта. Параметры импорта хранятся рядом с файлами. Для сборки архива из репозитория запустите `python3 -B tools/sound/pack.py --takes Takes --edits export --dest build`. Проверка ожидает установленный набор из `tools/sound/game.sha256`. Если поменяли монтаж, обновите контрольные суммы намеренно. Для фонового течения включён воспроизводимый режим Ogg. Версии библиотек и кодеков могут влиять на байтовое совпадение.

## English

Start with `HEMOWORKS-Sound.wav` or its MP3 copy. The first 18 seconds follow the six Blender shots. Construction, combat and the Spore Mother follow. In the game open **Codex → 3D model → Listen** or press S. Pausing the model also stops the sample. In Settings, **Mute the current** removes the underwater ambience on the field. The effects slider controls the model samples as well.

The Sound ZIP includes 67 mono 44.1 kHz event files with variants and group fallbacks, 28 mono 24 kHz model loops, a 24-second stereo current, the 18-second film mix, the 30-second preview and MP3 listening copies. Use the PCM files for loop points. Fallback samples duplicate the first variant. Six stereo 48 kHz takes were created with OpenAI Sound. Their edit lists, filters and mixes are in `tools/sound/mix.py`. No music is included.

Run the commands above in a Python environment with FFmpeg, libvorbis and libmp3lame. From the game checkout, use the path to the extracted `Takes` folder, add `--install` to replace the corresponding game audio and run a Godot import. Run `python3 -B tools/sound/verify.py` in the game repository to check the samples and loop boundaries against the 3D animations. The ZIP is verified with `sha256sum -c SHA256SUMS.txt` from its extracted root. Codec versions can affect byte-level comparisons.
