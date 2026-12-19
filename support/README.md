# Поддержка HEMOWORKS: сервер, игра и пульт

Три части:

| Что | Где | Зачем |
|---|---|---|
| Сервер | `support/server/worker.js` (+ `schema.sql`, `migrations/`, `wrangler.toml`) | Хранит письма и чат. Работает на Cloudflare Workers с базой D1, бесплатного тарифа хватает с большим запасом. |
| Окно в игре | `scripts/ui/support_panel.gd`, `scripts/core/support_client.gd` | Кнопка «Поддержка» в главном меню и в паузе. Две вкладки: «Написать письмо» (любой игрок) и «Чат с разработчиком» (только владельцы Supporter-DLC). |
| Пульт | `support/desk/` → `build/desk/HEMOWORKS_Desk.exe` | Твоё приложение: письма и чаты отдельными списками, непрочитанные, ответы, сведения о системе, закрытие и удаление тем. |

## Письма и чат: два отдельных канала

У игрока на сервере до двух тем, и они не смешиваются:

| Канал | Кто пишет | Где в игре | Лимит |
|---|---|---|---|
| `letter` | любой игрок | вкладка «Написать письмо»: слева письма игрока и ответы на них, справа новое письмо | 5 писем в день |
| `chat` | владельцы Supporter-DLC | вкладка «Чат с разработчиком» | 80 сообщений в день |

- Письмо попадает только в тему `letter`, строка чата только в тему `chat`. Чат без DLC сервер не
  принимает (`403 not_supporter`).
- Ответ из пульта уходит в ту тему, которая открыта. Ответ на письмо игрок видит рядом со своими
  письмами, ответ в чат видит в чате.
- Метка «Поддержка · ответ» в главном меню появляется, когда есть непрочитанный ответ в любом из
  двух каналов. В окне поддержки число новых ответов стоит на той вкладке, где они лежат.
- В пульте сверху три вкладки: «Все», «Письма», «Чаты». У каждой темы слева метка ПИСЬМО или ЧАТ.
  Если игрок писал и туда, и туда, под его именем есть кнопка «Чат этого игрока» или «Письма этого
  игрока».
- «Закрыть тему» закрывает только открытую тему. «Удалить» стирает обе темы игрока.

API сервера:

```
POST /v1/messages   {player_id, player_key, channel: "letter" | "chat", topic, text, name, meta, supporter}
GET  /v1/thread?player_id=&player_key=&channel=letter|chat&since=<id сообщения>
GET  /v1/status?player_id=&player_key=
     -> {unread, channels: {letter: {unread, exists, status}, chat: {unread, exists, status}}}

Пульт (заголовок Authorization: Bearer <ADMIN_TOKEN>):
GET  /admin/threads?channel=letter|chat|all&filter=all|unread|supporter|closed
GET  /admin/thread?player_id=&channel=letter|chat
POST /admin/reply   {player_id, channel, text}
POST /admin/status  {player_id, channel, status: "open" | "closed"}
POST /admin/delete  {player_id}
```

Сборки игры и пульта, выпущенные до разделения, продолжают работать с новым сервером. Они шлют
`kind` вместо `channel`, и сервер кладёт строку в нужный канал. `GET /v1/thread` без `channel`
отдаёт оба канала одним списком, как раньше. Ответ из старого пульта (без `channel`) уходит в ту
тему игрока, где он писал последним.

## 1. Развернуть сервер с нуля (один раз, ~15 минут)

Нужны бесплатный аккаунт Cloudflare и Node.js (https://nodejs.org, версия LTS).

```powershell
cd support\server
npx wrangler login
```
Откроется браузер, войди в свой аккаунт Cloudflare.

```powershell
npx wrangler d1 create hemoworks-support
```
Команда напечатает `database_id`. Впиши его в `wrangler.toml` в строку `database_id`.

```powershell
npx wrangler d1 execute hemoworks-support --remote --file=schema.sql
```
`schema.sql` создаёт базу сразу с двумя каналами. Миграция из раздела 2 новой базе не нужна.

```powershell
npx wrangler secret put ADMIN_TOKEN
```
Введи длинный случайный пароль (32+ символа). Это ключ от пульта, никому его не показывай.

```powershell
npx wrangler deploy
```
В конце будет адрес вида `https://hemoworks-support.<имя>.workers.dev`.

## 2. Обновление: письма и чат раздельно

Этот раздел для сервера, который уже работает со старой базой (одна тема на игрока). Выполни шаги
по порядку, один раз. Строки в базе не теряются: каждое сообщение получает канал, а тема игрока,
который и писал письма, и сидел в чате, делится на две.

Порядок важен: сначала база, сразу за ней сервер. Новый `worker.js` на старой базе отвечает
ошибкой 500. Старый `worker.js` на новой базе работает, только всё написанное в эту минуту попадёт
в письма.

```powershell
cd support\server
```

Шаг 1. Копия базы на диск. В файле лежат письма игроков, поэтому сохрани его вне папки проекта:
```powershell
npx wrangler d1 export hemoworks-support --remote --output="$env:USERPROFILE\Documents\hemoworks_support_backup.sql"
```

Шаг 2. Проверь, что база ещё старая. В списке колонок не должно быть `channel`:
```powershell
npx wrangler d1 execute hemoworks-support --remote --command "PRAGMA table_info(threads)"
```
Если `channel` уже есть, миграция выполнена раньше. Тогда пропусти шаги 3 и 4.

Шаг 3. Запиши, сколько сейчас тем и сообщений:
```powershell
npx wrangler d1 execute hemoworks-support --remote --command "SELECT (SELECT COUNT(*) FROM threads) AS threads, (SELECT COUNT(*) FROM messages) AS messages"
```

Шаг 4. Миграция:
```powershell
npx wrangler d1 execute hemoworks-support --remote --file=migrations/0001_channels.sql
```
Wrangler предупредит, что база на несколько секунд перестанет отвечать, и спросит разрешения.
Ответь `y`. Если файл не выполнится целиком, D1 сам вернёт базу в прежнее состояние, и команду
можно запустить снова. Повторный запуск на уже обновлённой базе останавливается на первой строке
с ошибкой `duplicate column name: channel` и ничего не меняет.

Шаг 5. Сразу после миграции выложи новый сервер:
```powershell
npx wrangler deploy
```

Шаг 6. Проверка:
```powershell
npx wrangler d1 execute hemoworks-support --remote --command "SELECT channel, COUNT(*) AS threads FROM threads GROUP BY channel"
npx wrangler d1 execute hemoworks-support --remote --command "SELECT channel, COUNT(*) AS messages FROM messages GROUP BY channel"
curl.exe https://hemoworks-support.hemoworks-support.workers.dev/health
```
Сообщений в сумме должно быть столько же, сколько в шаге 3. Тем станет больше на число игроков,
которые писали и письма, и в чат. `/health` (адрес сервера записан в `data/support.json`) должен
ответить `"channels":["letter","chat"]`.

Шаг 7. Пересобери пульт, чтобы он показывал письма и чаты отдельно (из корня проекта):
```powershell
cd ..\..
& "C:\Users\Пользователь\tools\godot\Godot_v4.7.2-stable_win64_console.exe" --headless --path support\desk --export-release "Windows Desktop" "..\..\build\desk\HEMOWORKS_Desk.exe"
```
Перед сборкой закрой запущенный пульт, иначе файл не перезапишется. Старый пульт с новым сервером
тоже работает, но у игрока с двумя темами открывает только ту, что обновилась последней.

Шаг 8. Собери и выложи новую сборку игры. Старые сборки у игроков продолжают отправлять письма и
чат, сервер сам разложит их по каналам.

Если что-то пошло не так:
```powershell
npx wrangler rollback
npx wrangler d1 time-travel restore hemoworks-support --timestamp=<время до шага 4, например 2026-12-05T10:00:00Z>
```
Первая команда возвращает прошлую версию `worker.js`. Вторая возвращает базу к указанному моменту
(бесплатный тариф хранит 7 дней). Всё, что игроки написали после этого момента, пропадёт, поэтому
откатывай базу только сразу после неудачной миграции.

## 3. Подключить игру

В `data/support.json` впиши адрес в `"endpoint"` и пересобери игру. Без адреса окно поддержки
открывается, но пишет «Сервер поддержки пока не подключён».

## 4. Подключить пульт

Запусти `build/desk/HEMOWORKS_Desk.exe`, нажми «Настройки», введи адрес сервера и `ADMIN_TOKEN`.
Пульт опрашивает сервер каждые 8 секунд. Когда приходит новое сообщение, он звенит, мигает
в панели задач и показывает число непрочитанных в заголовке окна. Ответ отправляется по Ctrl+Enter
и уходит в открытую тему: в письма или в чат.

## 5. Supporter-DLC (когда игра будет в Steam)

1. Создай в Steamworks DLC «Supporter» и впиши его app id в `data/support.json` →
   `"supporter_dlc_app_id"`.
2. Добавь в сборку GodotSteam (https://godotsteam.com): игра сама увидит синглтон `Steam` и проверит
   DLC через `isDLCInstalled`.
3. Чтобы чат нельзя было открыть подделкой на стороне игрока, включи проверку на сервере: впиши в
   `wrangler.toml` `STEAM_APP_ID` и `SUPPORTER_DLC_ID` и выполни `npx wrangler secret put STEAM_WEB_API_KEY`
   (издательский ключ Web API из Steamworks). Без этих ключей сервер верит флагу из игры.

## Проверка без интернета

```powershell
python support\server\dev_server.py --port 8787 --admin-token devtoken
```
Это локальная копия сервера с тем же API. Файл базы старого вида она обновляет при запуске той же
миграцией. Отладочная сборка игры подключается к ней с аргументами
`-- --support-endpoint=http://127.0.0.1:8787` (добавь `--supporter`, чтобы проверить чат), пульт
подключается к `http://127.0.0.1:8787` с токеном `devtoken`.

Автоматическая проверка входит в `python tools/qa.py` (строка «support: letter and supporter chat
land in separate threads»). Она поднимает такой сервер, отправляет из окна игры письмо и строку
чата и смотрит через `/admin/threads`, что на сервере получились две разные темы.

## Что хранится (для политики конфиденциальности)

- текст писем и сообщений чата, тема письма, необязательное имя, которое игрок ввёл сам;
- случайный номер игрока, который игра создаёт сама (не Steam ID, не почта);
- если игрок поставил галочку в письме: ОС, видеокарта, разрешение экрана, язык, режим и отсек,
  последние строки журнала игры (домашняя папка из путей вырезается);
- для ограничения частоты писем: хэш IP-адреса, он удаляется через 1–2 дня;
- при включённой проверке Steam: Steam ID владельца DLC.

Если игрок просит стереть данные, нажми в пульте «Удалить»: письма и чат этого игрока удаляются с
сервера целиком.

## Ограничения

Не больше 5 писем и 80 сообщений чата в день от одного игрока (счётчики раздельные), не больше 200
запросов в день с одного адреса. Длина сообщения до 2000 символов.
