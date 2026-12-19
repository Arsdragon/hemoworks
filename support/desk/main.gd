extends Control
## HEMOWORKS Desk: the developer's support console. A player has up to two separate threads on the
## server: letters (anyone) and the Supporter chat. Every thread gets a tab on the left with a
## channel mark (ПИСЬМО amber, ЧАТ pink), the channel tabs on top show letters and chats apart, and a
## reply always goes to the thread that is open. The right side shows that conversation, the
## player's system info and a reply box. It polls the support server every few seconds, rings and
## flashes the taskbar when someone new writes.
## Settings (server URL + admin token) live in user://desk.cfg.
## Debug: -- --server=URL --token=T --shot=PATH [--channel=all|letter|chat] [--open=letter|chat]
## [--letter] [--reply=TEXT] [--info] opens a thread of that channel and saves a screenshot.

const BG := Color(0.012, 0.03, 0.05)
const PANEL := Color(0.02, 0.05, 0.075, 0.96)
const BORDER := Color(0.36, 0.92, 0.95, 0.35)
const TEXT := Color(0.93, 0.98, 1.0)
const DIM := Color(0.58, 0.76, 0.82)
const ACCENT := Color(0.25, 0.96, 0.86)
const PINK := Color(1.0, 0.42, 0.56)
const AMBER := Color(1.0, 0.78, 0.30)
const GOOD := Color(0.42, 1.0, 0.64)
const BAD := Color(1.0, 0.34, 0.42)
const POLL := 8.0
## the two threads a player can have: letters (anyone) and the live chat (Supporter DLC)
const CHANNELS := [["all", "Все"], ["letter", "✉ Письма"], ["chat", "♥ Чаты"]]
const FILTERS := [["all", "Открытые"], ["unread", "Непрочитанные"], ["supporter", "♥ Supporter"], ["closed", "Закрытые"]]
const TOPICS := {"bug": "Ошибка или вылет", "question": "Вопрос", "idea": "Идея", "other": "Другое"}

var server := ""
var token := ""
var _channel := "all"   # which threads the list shows: all | letter | chat
var _filter := "all"
var _threads: Array = []
var _open_id := ""
var _open_channel := ""   # "" only with a server from before the split
var _open_updated := 0
var _open_thread: Dictionary = {}
var _open_others: Array = []   # the player's thread in the other channel, if any
var _last_unread := -1
var _args := {}

var _font: Font
var _bold: Font
var _status_dot: ColorRect
var _status_label: Label
var _totals_label: Label
var _channel_buttons := {}
var _filter_buttons := {}
var _tab_list: VBoxContainer
var _conv_title: Label
var _conv_sub: Label
var _conv_badge: Label
var _conv_chip: Label
var _other_btn: Button
var _info_btn: Button
var _state_btn: Button
var _delete_btn: Button
var _confirm: ConfirmationDialog
var _info_box: PanelContainer
var _info_text: TextEdit
var _msg_scroll: ScrollContainer
var _msg_list: VBoxContainer
var _reply: TextEdit
var _reply_btn: Button
var _empty: Label
var _settings: PanelContainer
var _set_server: LineEdit
var _set_token: LineEdit
var _ping: AudioStreamPlayer


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := str(a).trim_prefix("--").split("=", true, 1)
		_args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	_font = _sys_font(500)
	_bold = _sys_font(800)
	theme = _make_theme()
	_load_settings()
	if _args.has("server"):
		server = str(_args["server"])
	if _args.has("token"):
		token = str(_args["token"])
	if _args.has("server") and _args.has("token") and not _args.has("shot"):
		_store_settings()   # remember them, so a plain double-click connects next time
	if str(_args.get("channel", "")) in ["all", "letter", "chat"]:
		_channel = str(_args["channel"])
	_build()
	_ping = AudioStreamPlayer.new()
	_ping.stream = _make_ping()
	_ping.volume_db = -6.0
	add_child(_ping)
	var t := Timer.new()
	t.wait_time = POLL
	t.timeout.connect(_poll)
	add_child(t)
	t.start()
	if server == "" or token == "":
		_show_settings(true)
	else:
		_poll()
	if _args.has("shot"):
		_debug_shot()


# ------------------------------------------------------------------ layout

func _build() -> void:
	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var root := MarginContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		root.add_theme_constant_override("margin_" + side, 14)
	add_child(root)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	root.add_child(col)

	# top bar
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	col.add_child(top)
	var title := _label("HEMOWORKS · пульт поддержки", 24, ACCENT, true)
	top.add_child(title)
	_status_dot = ColorRect.new()
	_status_dot.custom_minimum_size = Vector2(10, 10)
	_status_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_status_dot.color = DIM
	top.add_child(_status_dot)
	_status_label = _label("нет связи", 14, DIM)
	top.add_child(_status_label)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(sp)
	_totals_label = _label("", 15, AMBER)
	top.add_child(_totals_label)
	top.add_child(_button("Обновить (F5)", _poll, 150))
	top.add_child(_button("Настройки", func(): _show_settings(true), 130))

	# channel tabs (letters and chats apart), then the state filters
	var filters := HBoxContainer.new()
	filters.add_theme_constant_override("separation", 6)
	col.add_child(filters)
	for c in CHANNELS:
		var ch: String = c[0]
		var b := _button(c[1], _set_channel.bind(ch), 0)
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(100 if ch == "all" else 170, 38)
		b.add_theme_font_override("font", _bold)
		if ch != "all":
			var acc := _channel_color(ch)
			b.add_theme_stylebox_override("pressed", _key(Color(acc.r * 0.22, acc.g * 0.22, acc.b * 0.22, 1.0), acc, 2))
			b.add_theme_stylebox_override("hover", _key(Color(acc.r * 0.14, acc.g * 0.14, acc.b * 0.14, 1.0), Color(acc, 0.8), 1))
			b.add_theme_color_override("font_pressed_color", acc)
		filters.add_child(b)
		_channel_buttons[ch] = b
	var gap := Control.new()
	gap.custom_minimum_size.x = 10
	filters.add_child(gap)
	var bar := ColorRect.new()
	bar.color = Color(BORDER, 0.5)
	bar.custom_minimum_size = Vector2(2, 26)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	filters.add_child(bar)
	var gap2 := Control.new()
	gap2.custom_minimum_size.x = 10
	filters.add_child(gap2)
	for f in FILTERS:
		var b := _button(f[1], _set_filter.bind(f[0]), 0)
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(110, 34)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		filters.add_child(b)
		_filter_buttons[f[0]] = b
	_update_channel_buttons({})
	_filter_buttons["all"].set_pressed_no_signal(true)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	col.add_child(body)

	# left: one tab per player
	var left := PanelContainer.new()
	left.custom_minimum_size.x = 380
	left.add_theme_stylebox_override("panel", _screen(PANEL, BORDER, 8, 0.0, 12.0))
	body.add_child(left)
	var ls := ScrollContainer.new()
	ls.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(ls)
	_tab_list = VBoxContainer.new()
	_tab_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tab_list.add_theme_constant_override("separation", 6)
	ls.add_child(_tab_list)

	# right: the conversation
	var right := PanelContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var rb := _screen(PANEL, BORDER, 14, 28.0, 18.0)
	rb.flesh = true
	right.add_theme_stylebox_override("panel", rb)
	MonitorBox.animate(right)
	body.add_child(right)
	var rc := VBoxContainer.new()
	rc.add_theme_constant_override("separation", 10)
	right.add_child(rc)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	rc.add_child(head)
	var names := VBoxContainer.new()
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(names)
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 10)
	names.add_child(name_row)
	_conv_chip = _chip("letter", 14)
	_conv_chip.visible = false
	name_row.add_child(_conv_chip)
	_conv_title = _label("", 22, TEXT, true)
	name_row.add_child(_conv_title)
	_conv_badge = _label("", 15, PINK, true)
	_conv_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_row.add_child(_conv_badge)
	_conv_sub = _label("", 13, DIM)
	names.add_child(_conv_sub)
	_info_btn = _button("Сведения о системе", _toggle_info, 190)
	_info_btn.toggle_mode = true
	head.add_child(_info_btn)
	_state_btn = _button("Закрыть тему", _toggle_state, 160)
	head.add_child(_state_btn)
	_delete_btn = _button("Удалить", _ask_delete, 110)
	_delete_btn.add_theme_color_override("font_color", BAD)
	head.add_child(_delete_btn)
	_confirm = ConfirmationDialog.new()
	_confirm.title = "Удалить переписку"
	_confirm.ok_button_text = "Удалить навсегда"
	_confirm.cancel_button_text = "Отмена"
	_confirm.confirmed.connect(_delete_thread)
	add_child(_confirm)

	# the same player's thread in the other channel (a letter writer who also chats, and back): a row
	# of its own under the head, so the head never gets wider than the window
	_other_btn = _button("", _open_other, 0)
	_other_btn.visible = false
	_other_btn.custom_minimum_size.y = 30
	_other_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_other_btn.add_theme_font_size_override("font_size", 13)
	rc.add_child(_other_btn)

	_info_box = PanelContainer.new()
	_info_box.visible = false
	_info_box.add_theme_stylebox_override("panel", _screen(Color(0.01, 0.03, 0.045, 0.95), Color(AMBER, 0.45), 8, 0.0, 8.0))
	_info_box.custom_minimum_size.y = 190
	rc.add_child(_info_box)
	_info_text = TextEdit.new()
	_info_text.editable = false
	_info_text.add_theme_font_size_override("font_size", 13)
	_info_text.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	_info_text.add_theme_stylebox_override("read_only", StyleBoxEmpty.new())
	_info_box.add_child(_info_text)

	_msg_scroll = ScrollContainer.new()
	_msg_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_msg_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rc.add_child(_msg_scroll)
	_msg_list = VBoxContainer.new()
	_msg_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_msg_list.add_theme_constant_override("separation", 10)
	_msg_scroll.add_child(_msg_list)
	_empty = _label("Выберите игрока слева. Новые письма и сообщения появятся там сами.", 16, DIM)
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_msg_list.add_child(_empty)

	var reply_row := HBoxContainer.new()
	reply_row.add_theme_constant_override("separation", 10)
	rc.add_child(reply_row)
	_reply = TextEdit.new()
	_reply.placeholder_text = "Ответ игроку (Ctrl+Enter отправляет)"
	_reply.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_reply.custom_minimum_size = Vector2(0, 84)
	_reply.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reply.add_theme_font_size_override("font_size", 16)
	_reply.add_theme_stylebox_override("normal", _screen(Color(0.01, 0.035, 0.05, 0.95), Color(ACCENT, 0.45), 10, 0.0, 8.0))
	_reply.add_theme_stylebox_override("focus", _screen(Color(0.01, 0.04, 0.06, 0.98), ACCENT, 10, 0.0, 8.0))
	_reply.gui_input.connect(_on_reply_key)
	reply_row.add_child(_reply)
	_reply_btn = _button("Ответить", _send_reply, 150)
	_reply_btn.custom_minimum_size.y = 84
	_reply_btn.add_theme_stylebox_override("normal", _key(Color(0.06, 0.24, 0.24, 1.0), ACCENT, 2))
	reply_row.add_child(_reply_btn)
	_set_conversation_enabled(false)
	_build_settings()


func _build_settings() -> void:
	_settings = PanelContainer.new()
	_settings.visible = false
	_settings.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_settings.custom_minimum_size = Vector2(620, 0)
	var sb := _screen(PANEL, BORDER, 22, 24.0, 18.0)
	sb.flesh = true
	_settings.add_theme_stylebox_override("panel", sb)
	add_child(_settings)
	var c := VBoxContainer.new()
	c.add_theme_constant_override("separation", 10)
	_settings.add_child(c)
	c.add_child(_label("Подключение к серверу поддержки", 22, ACCENT, true))
	c.add_child(_label("Адрес сервера (из support/README.md, шаг «Развернуть»):", 14, DIM))
	_set_server = LineEdit.new()
	_set_server.placeholder_text = "https://hemoworks-support.<имя>.workers.dev"
	c.add_child(_set_server)
	c.add_child(_label("Токен администратора (ADMIN_TOKEN):", 14, DIM))
	_set_token = LineEdit.new()
	_set_token.secret = true
	c.add_child(_set_token)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 10)
	c.add_child(row)
	row.add_child(_button("Отмена", func(): _show_settings(false), 130))
	row.add_child(_button("Сохранить и подключиться", _save_settings, 260))


# ------------------------------------------------------------------ data

func _poll() -> void:
	if server == "" or token == "":
		return
	var q := "/admin/threads?filter=" + _filter
	if _channel != "all":
		q += "&channel=" + _channel
	_http_get(q, func(ok: bool, d: Dictionary):
		_set_online(ok)
		if not ok:
			return
		var raw = d.get("threads", [])
		_threads = raw if typeof(raw) == TYPE_ARRAY else []
		var tv = d.get("totals", {})
		var totals: Dictionary = tv if typeof(tv) == TYPE_DICTIONARY else {}
		var unread := int(totals.get("unread", 0))
		if totals.has("letter"):
			_totals_label.text = "Открыто: писем %d, чатов %d · непрочитанных: %d" % [
				int(_total_of(totals, "letter").get("threads", 0)), int(_total_of(totals, "chat").get("threads", 0)), unread]
		else:
			_totals_label.text = "Открытых тем: %d · непрочитанных сообщений: %d" % [int(totals.get("threads", 0)), unread]
		_update_channel_buttons(totals)
		DisplayServer.window_set_title(("(%d) " % unread if unread > 0 else "") + "HEMOWORKS Desk")
		if _last_unread >= 0 and unread > _last_unread:
			_ping.play()
			DisplayServer.window_request_attention()
		_last_unread = unread
		_rebuild_tabs()
		if _open_id != "":
			for t in _threads:
				if typeof(t) != TYPE_DICTIONARY:
					continue
				var td: Dictionary = t
				if str(td.get("player_id", "")) == _open_id and _chan(td) == _open_channel and int(td.get("updated", 0)) > _open_updated:
					_open(_open_id, _open_channel)
					break
	)


## Channel tab captions with the unread count of each channel (all open threads, any filter).
func _update_channel_buttons(totals: Dictionary) -> void:
	for c in CHANNELS:
		var ch: String = c[0]
		var b: Button = _channel_buttons.get(ch, null)
		if b == null:
			continue
		b.set_pressed_no_signal(ch == _channel)
		var n := int(totals.get("unread", 0)) if ch == "all" else int(_total_of(totals, ch).get("unread", 0))
		b.text = str(c[1]) + ("  · %d" % n if n > 0 else "")
		if n > 0:
			b.add_theme_color_override("font_color", AMBER if ch == "all" else _channel_color(ch))
		else:
			b.remove_theme_color_override("font_color")


func _total_of(totals: Dictionary, ch: String) -> Dictionary:
	var v = totals.get(ch, {})
	return v if typeof(v) == TYPE_DICTIONARY else {}


func _rebuild_tabs() -> void:
	for c in _tab_list.get_children():
		c.queue_free()
	if _threads.is_empty():
		var empty := "Писем пока нет." if _channel == "letter" else ("Чатов пока нет." if _channel == "chat" else "Здесь пока пусто.")
		_tab_list.add_child(_label(empty, 15, DIM))
		return
	for t in _threads:
		if typeof(t) == TYPE_DICTIONARY:
			_tab_list.add_child(_tab(t))


## One thread: channel mark, player name (♥ for supporters), age, unread pill, last line.
func _tab(t: Dictionary) -> Button:
	var pid := str(t.get("player_id", ""))
	var ch := _chan(t)
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 74)
	b.focus_mode = Control.FOCUS_NONE
	var active := pid == _open_id and ch == _open_channel
	var supporter := int(t.get("supporter", 0)) == 1
	var accent: Color = _channel_color(ch)
	b.add_theme_stylebox_override("normal", _key(Color(accent.r * 0.16, accent.g * 0.16, accent.b * 0.16, 1.0) if active else Color(0.02, 0.055, 0.075, 1.0), Color(accent, 0.9 if active else 0.35), 2 if active else 1))
	b.add_theme_stylebox_override("hover", _key(Color(accent.r * 0.11, accent.g * 0.11, accent.b * 0.11, 1.0), Color(accent, 0.8), 1))
	b.add_theme_stylebox_override("pressed", _key(Color(accent.r * 0.16, accent.g * 0.16, accent.b * 0.16, 1.0), accent, 2))
	b.pressed.connect(_open.bind(pid, ch))
	var m := MarginContainer.new()
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right"]:
		m.add_theme_constant_override("margin_" + side, 12)
	m.add_theme_constant_override("margin_top", 8)
	b.add_child(m)
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 2)
	m.add_child(v)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	row.add_child(_chip(ch, 11))
	var nm := _label(("♥ " if supporter else "") + _player_name(t), 16, PINK if supporter else TEXT, true)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nm.clip_text = true
	row.add_child(nm)
	row.add_child(_label(_ago(int(t.get("updated", 0))), 12, DIM))
	var unread := int(t.get("unread_dev", 0))
	if unread > 0:
		var pill := _label("  %d  " % unread, 13, BG, true)
		var ps := StyleBoxFlat.new()
		ps.bg_color = accent
		ps.set_corner_radius_all(9)
		pill.add_theme_stylebox_override("normal", ps)
		row.add_child(pill)
	var last := str(t.get("last_text", "")).replace("\n", " ")
	if str(t.get("last_sender", "")) == "dev":
		last = "Вы: " + last
	var lp := _label(last.left(70), 13, DIM)
	lp.clip_text = true
	v.add_child(lp)
	for c in v.get_children():
		if c is Control:
			c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c in row.get_children():
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b


## Opens one thread of a player: channel "letter" or "chat" ("" = whatever the server picks, only for
## a server from before the split).
func _open(pid: String, channel: String = "") -> void:
	var q := "/admin/thread?player_id=" + pid.uri_encode()
	if channel != "":
		q += "&channel=" + channel
	_http_get(q, func(ok: bool, d: Dictionary):
		if not ok:
			return
		var tv = d.get("thread", {})
		var thread: Dictionary = tv if typeof(tv) == TYPE_DICTIONARY else {}
		var got := _chan(thread)
		var reopened := pid != _open_id or got != _open_channel
		_open_id = pid
		_open_channel = got
		_open_thread = thread
		var ov = d.get("others", [])
		_open_others = ov if typeof(ov) == TYPE_ARRAY else []
		_open_updated = int(thread.get("updated", 0))
		var mv = d.get("messages", [])
		_show_conversation(mv if typeof(mv) == TYPE_ARRAY else [], reopened)
		_rebuild_tabs()
	)


func _open_other() -> void:
	if _open_id == "" or not _other_btn.has_meta("channel"):
		return
	_open(_open_id, str(_other_btn.get_meta("channel")))


func _show_conversation(messages: Array, reopened: bool) -> void:
	var t := _open_thread
	var ch := _open_channel
	var acc := _channel_color(ch)
	var supporter := int(t.get("supporter", 0)) == 1
	_conv_chip.visible = ch != ""
	_style_chip(_conv_chip, ch)
	_conv_title.text = _player_name(t)
	_conv_badge.text = "♥ Supporter" if supporter else ""
	var closed := str(t.get("status", "open")) == "closed"
	var since := "в чате с %s" if ch == "chat" else "пишет с %s"
	_conv_sub.text = ("id %s · " + since + "%s") % [str(t.get("player_id", "")).left(12), _date(int(t.get("created", 0))), " · тема закрыта" if closed else ""]
	_state_btn.text = "Вернуть в работу" if closed else "Закрыть тему"
	_info_text.text = _meta_text(str(t.get("meta", "")))
	# the same player's other thread, one click away
	_other_btn.visible = false
	for o in _open_others:
		if typeof(o) != TYPE_DICTIONARY:
			continue
		var od: Dictionary = o
		var och := str(od.get("channel", ""))
		if och == "" or och == ch:
			continue
		var n := int(od.get("unread_dev", 0))
		_other_btn.text = ("Чат этого игрока" if och == "chat" else "Письма этого игрока") + (" · %d" % n if n > 0 else "") + "  →"
		_other_btn.add_theme_color_override("font_color", _channel_color(och))
		_other_btn.set_meta("channel", och)
		_other_btn.visible = true
	# the reply box says where the answer goes
	if ch == "chat":
		_reply.placeholder_text = "Ответ в чат игрока (Ctrl+Enter отправляет)"
		_reply_btn.text = "Ответить в чат"
	else:
		_reply.placeholder_text = "Ответ на письмо: игрок увидит его рядом со своими письмами (Ctrl+Enter отправляет)"
		_reply_btn.text = "Ответить письмом"
	var dark := Color(acc.r * 0.24, acc.g * 0.24, acc.b * 0.24, 1.0)
	_reply_btn.add_theme_stylebox_override("normal", _key(dark, acc, 2))
	_reply_btn.add_theme_stylebox_override("hover", _key(Color(acc.r * 0.34, acc.g * 0.34, acc.b * 0.34, 1.0), acc, 2))
	_reply_btn.add_theme_color_override("font_color", TEXT)
	_reply.add_theme_stylebox_override("normal", _screen(Color(0.01, 0.035, 0.05, 0.95), Color(acc, 0.45), 10, 0.0, 8.0))
	_reply.add_theme_stylebox_override("focus", _screen(Color(0.01, 0.04, 0.06, 0.98), acc, 10, 0.0, 8.0))
	if reopened:
		_reply.text = ""
	for c in _msg_list.get_children():
		c.queue_free()
	for m in messages:
		if typeof(m) == TYPE_DICTIONARY:
			_msg_list.add_child(_bubble(m))
	_set_conversation_enabled(true)
	await get_tree().process_frame
	await get_tree().process_frame
	if is_instance_valid(_msg_scroll):
		_msg_scroll.scroll_vertical = int(_msg_scroll.get_v_scroll_bar().max_value)


func _bubble(m: Dictionary) -> Control:
	var mine := str(m.get("sender", "")) == "dev"
	var ch := str(m.get("channel", m.get("kind", "")))
	var row := HBoxContainer.new()
	var gap := Control.new()
	gap.custom_minimum_size.x = 90
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var bubble := PanelContainer.new()
	var accent: Color = ACCENT if mine else (PINK if ch == "chat" else AMBER)
	bubble.add_theme_stylebox_override("panel", _screen(Color(0.03, 0.12, 0.13, 0.95) if mine else Color(0.10, 0.04, 0.08, 0.95), Color(accent, 0.6), 12, 0.0, 10.0))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	bubble.add_child(v)
	var who := "Вы" if mine else ("Чат" if ch == "chat" else "Письмо")
	var topic := str(m.get("topic", ""))
	if TOPICS.has(topic):
		who += " · " + str(TOPICS[topic])
	v.add_child(_label(who + "   " + _date(int(m.get("ts", 0))), 13, Color(accent, 0.95)))
	var text := _label(str(m.get("text", "")), 16, TEXT)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var widest := 0.0
	for line in text.text.split("\n"):
		widest = maxf(widest, _font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x)
	text.custom_minimum_size.x = clampf(widest + 6.0, 140.0, 560.0)
	v.add_child(text)
	if mine:
		row.add_child(gap)
		row.add_child(bubble)
	else:
		row.add_child(bubble)
		row.add_child(gap)
	return row


## The reply goes to the open thread's channel: a letter is answered among the letters, a chat line
## in the chat.
func _send_reply() -> void:
	var text := _reply.text.strip_edges()
	if _open_id == "" or text == "":
		return
	var pid := _open_id
	var ch := _open_channel
	var body := {"player_id": pid, "text": text}
	if ch != "":
		body["channel"] = ch
	_reply_btn.disabled = true
	_http_post("/admin/reply", body, func(ok: bool, _d: Dictionary):
		_reply_btn.disabled = false
		if ok:
			if pid == _open_id and ch == _open_channel:
				_reply.text = ""
				_open(pid, ch)
			_poll()
		else:
			_status_label.text = "ответ не ушёл, попробуйте ещё раз"
	)


## Closes or reopens the open thread only (the player's other channel keeps its state).
func _toggle_state() -> void:
	if _open_id == "":
		return
	var pid := _open_id
	var ch := _open_channel
	var closed := str(_open_thread.get("status", "open")) == "closed"
	var body := {"player_id": pid, "status": "open" if closed else "closed"}
	if ch != "":
		body["channel"] = ch
	_http_post("/admin/status", body, func(ok: bool, _d: Dictionary):
		if ok:
			if pid == _open_id and ch == _open_channel:
				_open(pid, ch)
			_poll()
	)


## When a player asks to erase their data: removes everything of that player (letters and chat).
func _ask_delete() -> void:
	if _open_id == "":
		return
	_confirm.dialog_text = "Стереть все письма и чат игрока «%s» с сервера? Это нельзя отменить." % _player_name(_open_thread)
	_confirm.popup_centered()


func _delete_thread() -> void:
	_http_post("/admin/delete", {"player_id": _open_id}, func(ok: bool, _d: Dictionary):
		if ok:
			_open_id = ""
			_open_channel = ""
			_open_thread = {}
			_open_others = []
			for c in _msg_list.get_children():
				c.queue_free()
			_set_conversation_enabled(false)
			_poll()
	)


func _toggle_info() -> void:
	_info_box.visible = _info_btn.button_pressed


func _set_channel(ch: String) -> void:
	_channel = ch
	for k in _channel_buttons:
		var b: Button = _channel_buttons[k]
		b.set_pressed_no_signal(k == ch)
	_poll()


func _set_filter(f: String) -> void:
	_filter = f
	for k in _filter_buttons:
		var b: Button = _filter_buttons[k]
		b.set_pressed_no_signal(k == f)
	_poll()


func _on_reply_key(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k != null and k.pressed and k.keycode in [KEY_ENTER, KEY_KP_ENTER] and k.ctrl_pressed:
		_reply.accept_event()
		_send_reply()


func _unhandled_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo and k.keycode == KEY_F5:
		_poll()


func _set_conversation_enabled(on: bool) -> void:
	_reply.editable = on
	_reply_btn.disabled = not on
	_state_btn.disabled = not on
	_delete_btn.disabled = not on
	_info_btn.disabled = not on
	if not on:
		_conv_title.text = "Нет открытой темы"
		_conv_badge.text = ""
		_conv_sub.text = ""
		_conv_chip.visible = false
		_other_btn.visible = false
		_reply.placeholder_text = "Выберите письмо или чат слева"
		_reply_btn.text = "Ответить"


func _set_online(ok: bool) -> void:
	_status_dot.color = GOOD if ok else BAD
	var now := Time.get_time_dict_from_system()
	_status_label.text = ("на связи · %02d:%02d:%02d" % [now.hour, now.minute, now.second]) if ok else "нет связи с сервером"


# ------------------------------------------------------------------ settings

func _show_settings(on: bool) -> void:
	_settings.visible = on
	if on:
		_set_server.text = server
		_set_token.text = token
		_set_server.grab_focus()


func _save_settings() -> void:
	server = _set_server.text.strip_edges().trim_suffix("/")
	token = _set_token.text.strip_edges()
	_store_settings()
	_show_settings(false)
	_last_unread = -1
	_poll()


func _store_settings() -> void:
	var cf := ConfigFile.new()
	cf.set_value("desk", "server", server)
	cf.set_value("desk", "token", token)
	cf.save("user://desk.cfg")


func _load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load("user://desk.cfg") == OK:
		server = str(cf.get_value("desk", "server", ""))
		token = str(cf.get_value("desk", "token", ""))


# ------------------------------------------------------------------ http

func _http_get(path: String, done: Callable) -> void:
	_request(path, HTTPClient.METHOD_GET, "", done)


func _http_post(path: String, body: Dictionary, done: Callable) -> void:
	_request(path, HTTPClient.METHOD_POST, JSON.stringify(body), done)


## Many home networks hand out IPv6 addresses that go nowhere, and Godot tries IPv6 first, so a
## request can hang until the timeout. Talk to the server over IPv4 when it has an IPv4 address,
## keeping its real name for TLS (SNI + certificate check) and the Host header.
func ipv4_url(http: HTTPRequest, url: String, headers: PackedStringArray) -> String:
	var cut := url.find("://")
	if cut < 0 or url.left(cut) != "https":
		return url
	var rest := url.substr(cut + 3)
	var slash := rest.find("/")
	var host_port := rest if slash < 0 else rest.left(slash)
	var tail := "" if slash < 0 else rest.substr(slash)
	var host := host_port.get_slice(":", 0)
	if host.is_valid_ip_address():
		return url
	var v4 := IP.resolve_hostname(host, IP.TYPE_IPV4)
	if v4 == "":
		return url
	http.set_tls_options(TLSOptions.client(null, host))
	headers.append("Host: " + host_port)
	var port := "" if host_port.find(":") < 0 else ":" + host_port.get_slice(":", 1)
	return "https://" + v4 + port + tail


func _request(path: String, method: int, body: String, done: Callable) -> void:
	var http := HTTPRequest.new()
	http.timeout = 12.0
	add_child(http)
	http.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, raw: PackedByteArray):
		http.queue_free()
		var d = JSON.parse_string(raw.get_string_from_utf8()) if raw.size() > 0 else null
		var dd: Dictionary = d if typeof(d) == TYPE_DICTIONARY else {}
		var ok := result == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300 and bool(dd.get("ok", false))
		if code == 401:
			_status_label.text = "сервер не принял токен, проверьте настройки"
		done.call(ok, dd))
	var headers := PackedStringArray(["Content-Type: application/json", "Authorization: Bearer " + token])
	var url := ipv4_url(http, server + path, headers)
	if http.request(url, headers, method, body) != OK:
		http.queue_free()
		done.call(false, {})


# ------------------------------------------------------------------ helpers

## A thread's channel: "letter" or "chat" ("" from a server made before the split).
func _chan(t: Dictionary) -> String:
	var ch := str(t.get("channel", ""))
	return ch if ch in ["letter", "chat"] else ""


func _channel_color(ch: String) -> Color:
	if ch == "chat":
		return PINK
	if ch == "letter":
		return AMBER
	return ACCENT


## The small channel mark on thread tabs and in the conversation head.
func _chip(ch: String, size: int) -> Label:
	var l := _label("", size, AMBER, true)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_style_chip(l, ch)
	return l


func _style_chip(l: Label, ch: String) -> void:
	var acc := _channel_color(ch)
	l.text = "ЧАТ" if ch == "chat" else ("ПИСЬМО" if ch == "letter" else "ПЕРЕПИСКА")
	l.add_theme_color_override("font_color", acc)
	var s := StyleBoxFlat.new()
	s.bg_color = Color(acc, 0.14)
	s.border_color = Color(acc, 0.75)
	s.set_border_width_all(1)
	s.set_corner_radius_all(6)
	s.content_margin_left = 7.0
	s.content_margin_right = 7.0
	s.content_margin_top = 1.0
	s.content_margin_bottom = 1.0
	l.add_theme_stylebox_override("normal", s)


func _player_name(t: Dictionary) -> String:
	var n := str(t.get("name", "")).strip_edges()
	return n if n != "" else "Игрок #" + str(t.get("player_id", "")).left(6)


func _meta_text(meta: String) -> String:
	var d = JSON.parse_string(meta) if meta != "" else null
	if typeof(d) != TYPE_DICTIONARY:
		return "Игрок не приложил сведения о системе."
	var lines := []
	for k in ["game", "build", "os", "gpu", "gpu_vendor", "screen", "lang", "locale", "mode", "level", "time"]:
		if d.has(k):
			lines.append("%s: %s" % [k, str(d[k])])
	if str(d.get("log", "")) != "":
		lines.append("\n--- журнал игры (последние строки) ---\n" + str(d["log"]))
	return "\n".join(lines)


func _ago(ts_ms: int) -> String:
	if ts_ms <= 0:
		return ""
	var s := int(Time.get_unix_time_from_system()) - int(ts_ms / 1000)
	if s < 60:
		return "сейчас"
	if s < 3600:
		return "%d мин" % (s / 60)
	if s < 86400:
		return "%d ч" % (s / 3600)
	return _date(ts_ms).left(5)


func _date(ts_ms: int) -> String:
	if ts_ms <= 0:
		return ""
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var d := Time.get_datetime_dict_from_unix_time(int(ts_ms / 1000) + bias)
	return "%02d.%02d %02d:%02d" % [d.day, d.month, d.hour, d.minute]


func _label(text: String, size: int, color: Color, bold: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if bold:
		l.add_theme_font_override("font", _bold)
	return l


func _button(text: String, cb: Callable, w: int) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	if w > 0:
		b.custom_minimum_size = Vector2(w, 36)
	b.pressed.connect(cb)
	return b


func _screen(bg: Color, border: Color, pad: int, grid: float, cut: float) -> MonitorBox:
	var s := MonitorBox.new()
	s.bg_color = bg
	s.border_color = border
	s.accent = Color(border.r, border.g, border.b, clampf(border.a * 2.2 + 0.15, 0.35, 0.95))
	s.cut = cut
	s.grid = grid
	s.bracket_len = clampf(cut * 1.4, 8.0, 26.0)
	s.set_content_margin_all(pad)
	return s


func _key(bg: Color, border: Color, w: int) -> MonitorBox:
	var s := MonitorBox.new()
	s.bg_color = bg
	s.border_color = border
	s.border_w = float(w)
	s.accent = border
	s.cut = 7.0
	s.grid = 0.0
	s.brackets = false
	s.glare = false
	s.set_content_margin_all(8)
	return s


func _sys_font(weight: int) -> Font:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "Arial"])
	f.font_weight = weight
	return f


func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font = _font
	t.default_font_size = 16
	t.set_color("font_color", "Label", TEXT)
	t.set_stylebox("normal", "Button", _key(Color(0.03, 0.08, 0.11, 0.95), Color(ACCENT, 0.42), 1))
	t.set_stylebox("hover", "Button", _key(Color(0.05, 0.19, 0.21, 1.0), ACCENT, 1))
	t.set_stylebox("pressed", "Button", _key(Color(0.08, 0.32, 0.31, 1.0), ACCENT, 2))
	t.set_stylebox("disabled", "Button", _key(Color(0.03, 0.05, 0.07, 0.8), Color(BORDER, 0.12), 1))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_disabled_color", "Button", Color(DIM, 0.5))
	t.set_stylebox("normal", "LineEdit", _key(Color(0.01, 0.035, 0.05, 0.95), Color(BORDER, 0.5), 1))
	t.set_stylebox("focus", "LineEdit", _key(Color(0.01, 0.04, 0.06, 0.98), ACCENT, 1))
	t.set_color("font_color", "TextEdit", TEXT)
	t.set_color("font_readonly_color", "TextEdit", Color(0.82, 0.9, 0.92))
	for sb in ["VScrollBar", "HScrollBar"]:
		var grab := StyleBoxFlat.new()
		grab.bg_color = Color(ACCENT, 0.45)
		grab.set_corner_radius_all(4)
		grab.set_content_margin_all(3)
		t.set_stylebox("grabber", sb, grab)
		t.set_stylebox("grabber_highlight", sb, grab)
		t.set_stylebox("scroll", sb, StyleBoxEmpty.new())
	return t


func _make_ping() -> AudioStreamWAV:
	# a soft two-note "you've got mail" chime, generated so the app needs no sound files
	var rate := 22050
	var data := PackedByteArray()
	for note in [[880.0, 0.12], [1320.0, 0.22]]:
		var n := int(rate * float(note[1]))
		for i in n:
			var env: float = minf(1.0, float(i) / 200.0) * (1.0 - float(i) / float(n))
			var v := int(clampf(sin(TAU * float(note[0]) * float(i) / float(rate)) * env * 0.5, -1.0, 1.0) * 32767.0)
			data.append(v & 0xFF)
			data.append((v >> 8) & 0xFF)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	return w


func _debug_shot() -> void:
	for i in 60:
		await get_tree().process_frame
	if not _threads.is_empty():
		var want := "letter" if _args.has("letter") else str(_args.get("open", "chat"))
		var pick: Dictionary = {}
		for t in _threads:
			if typeof(t) == TYPE_DICTIONARY and _chan(t) == want:
				pick = t
				break
		if pick.is_empty() and typeof(_threads[0]) == TYPE_DICTIONARY:
			pick = _threads[0]
		_open(str(pick.get("player_id", "")), _chan(pick))
		for i in 60:
			await get_tree().process_frame
		if _args.has("reply"):
			_reply.text = str(_args["reply"])
			_send_reply()
			for i in 60:
				await get_tree().process_frame
		if _args.has("info"):
			_info_btn.button_pressed = true
			_toggle_info()
			for i in 20:
				await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(str(_args["shot"]))
	print("DESK shot threads=", _threads.size(), " channel=", _channel, " open=", _open_id, " open_channel=", _open_channel)
	get_tree().quit()
