# HEMOWORKS · Данные игрока / Player data

Обновлено 30 декабря 2026 года. Это описание поведения текущей версии и подготовленных функций Steam. Перед выходом в магазине владелец проекта должен проверить контактные данные и юридические требования своей страны.

## Русский

### Игра и сайт

Разработчик HEMOWORKS — Arsdrako. Для игры на компьютере или Android регистрация не нужна. Настройки, профиль, достижения и сохранённые партии хранятся на устройстве. Браузерная версия хранит прогресс в данных сайта, если браузер разрешает это. Очистка данных, приватное окно или удаление приложения могут привести к потере локального прогресса.

При экспорте партии игра записывает один файл JSON с картой, состоянием боя и другими данными этой партии. Профиль игрока и переписка с поддержкой в него не включаются. Импорт и проверка файла выполняются на устройстве. Способ передачи файла другому человеку или на другое устройство выбираете вы.

При загрузке сайта и браузерной версии запросы получает хостинг ChatGPT Sites. Лаборатория на сайте загружает выбранную модель с этого же сайта. Сборки игры и архивы размещены на GitHub. Локальный просмотрщик из архива Blender открывает файлы с устройства. Эти сервисы могут получать IP-адрес и обычные технические данные запроса. Если вы проверяете контрольную сумму через сайт, выбранный файл читается на вашем устройстве. Сам файл не отправляется разработчику.

### Поддержка в настольной версии

Отправка письма добровольна. В Android и браузерной сборке RC 3 встроенная поддержка отключена. В Windows и Linux игру можно использовать без переписки.

- При первом обращении игра создаёт на устройстве случайный номер и секретный ключ. Они подтверждают доступ к переписке. Не делитесь файлом `support_id.json` или полными адресами запросов. На компьютере с общим профилем ОС другой пользователь этого профиля может прочитать ответы.
- В поддержку передаются номер, ключ для проверки, текст, тема и указанное вами имя. Сервер сохраняет хеш ключа. При наличии локальной учётной записи поддержки игра проверяет ответы в меню и периодически обновляет открытый диалог.
- Если вы включили системные сведения, к письму могут добавиться версия игры и ОС, параметры видеокарты и экрана, язык, режим игры, отсек, длительность игры и последние строки журналов. Игра пытается убрать путь к домашней папке. В журналах могут остаться личные данные. При сомнениях отключите вложение.
- Обращения проходят через Cloudflare Workers и D1. Текст, ответы и приложенные сведения нужны для разбора обращения и исправления ошибок. Для ограничения частоты запросов используется дневной хеш IP-адреса. Старые счётчики удаляются при последующих обращениях. Хостинг может отдельно вести технические журналы.
- В текущей реализации нет автоматического удаления переписки через фиксированный срок. Для удаления напишите разработчику из той же игры, пока сохранился ключ. Функция удаления в пульте поддержки удаляет обе темы и их сообщения. Удаление локального файла само по себе не удаляет переписку на сервере.

### Подготовленная версия Steam

В открытых сборках Steam не подключён. При запуске будущей сборки с интеграцией Steam ID используется для разделения локальных профилей. При включении функций платформы Steam может обрабатывать достижения и выбранные сохранения. Перед отправкой сообщения в чат Supporter игра запросит билет Steam, который сервер использует для проверки покупки и привязки Steam ID к переписке. В коде новой версии сервера билет не сохраняется в таблице сообщений, его временный хеш защищает от повторной отправки. Письму билет не нужен.

Для общих вопросов используйте [раздел проекта на GitHub](https://github.com/Arsdragon/hemoworks/issues). Обращения там общедоступны. Не прикладывайте ключи, личную переписку, сохранения и необработанные журналы.

## English

### Game and website

HEMOWORKS is developed by Arsdrako. No account is required to play the desktop or Android builds. Settings, progress, achievements and saves stay on your device. In a browser, progress uses site storage where permitted. Clearing this data, using private browsing or removing the app can result in lost local progress.

Exporting creates a JSON file for one run, including its map and combat state. It excludes your player profile and support correspondence. Import and validation run locally. You choose how to transfer the file to another person or device.

ChatGPT Sites hosts the website and browser game. The online 3D lab fetches the selected model from that site. GitHub hosts the game builds and archives. The offline viewer in the Blender ZIP reads the model data from your device. These services may receive your IP address and normal request metadata. Checking a file's checksum in the browser reads the file on your device. The file is not uploaded to the developer.

### Desktop support

Sending a letter is optional. In-game support is disabled in the Android and browser builds of RC 3. Windows and Linux players can play without contacting support.

- The game generates a random player ID and a local secret when you first contact support. They provide access to your correspondence. Keep `support_id.json` and full request URLs private. People sharing the same OS account may have access to your messages.
- The service receives your ID and key for authentication, your message, subject and any name you enter. The database stores a hash of the key. Once a local support identity exists, the game checks for replies from the menu and refreshes an open conversation periodically.
- If enabled, diagnostics may include the game and OS versions, graphics hardware, screen size, language, mode, ward, play time and recent game or crash log lines. The game attempts to remove your home directory path. Logs can still contain private information. Leave the attachment off if you are unsure.
- Cloudflare Workers and D1 process support messages. The developer uses the correspondence and attachments to respond and fix problems. The service uses a daily hash of the IP address for rate limiting and cleans old counters on later requests. The hosting provider may keep separate operational logs.
- Messages have no fixed automatic expiry in the current implementation. To request removal, send a letter from the same installation while you still have the key. The support desk can remove both threads and their messages. Deleting the local identity alone does not erase remote messages.

### Planned Steam integration

The public builds do not connect to Steam. In a future Steam build the Steam ID separates local player profiles. Steam may process achievements and selected saves if those services are enabled. Before a Supporter chat message is sent, the client requests a Steam ticket. The server uses it to verify ownership and associate the Steam ID with the conversation. The new server code keeps a temporary digest to stop replay and omits the raw ticket from the message table. Letters do not need a Steam ticket.

For general questions see [the public issue tracker](https://github.com/Arsdragon/hemoworks/issues). Keep private correspondence, keys, saves and raw logs out of public issues.
