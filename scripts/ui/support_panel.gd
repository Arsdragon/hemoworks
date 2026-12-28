class_name SupportPanel
extends PanelContainer
## The support window (main menu and pause menu). Two separate conversations with the developer:
## "Написать письмо": letters anyone can send, with the player's own letters and the replies beside
## the form; "Чат с разработчиком": the live chat of Supporter DLC owners. Each is its own thread on
## the server (see SupportClient), so a letter never shows up in the chat and the other way round.

signal closed

const TOPICS := ["SUP_TOPIC_BUG", "SUP_TOPIC_QUESTION", "SUP_TOPIC_IDEA", "SUP_TOPIC_OTHER"]
const TOPIC_IDS := ["bug", "question", "idea", "other"]
const CHANNELS := ["letter", "chat"]

static var _last_page := "letter"   # the tab the window was left on (this session)

var _client: SupportClient
var _page := "letter"
var _tabs := {}                     # channel -> tab Button
var _pages := {}                    # channel -> page Control
## channel -> {"list", "scroll", "note", "last_id", "seen", "base", "loading", "narrow"}: one message
## log per channel; "seen" = loaded once, so later developer messages are new replies
var _logs := {}
var _unread := {"letter": 0, "chat": 0}   # replies not seen yet in the tab that is not open
var _status_seen := false
var _poll: Timer
var _supporter := false
var _sending := false
# letters
var _topic: OptionButton
var _name: LineEdit
var _text: TextEdit
var _attach: CheckBox
var _send_btn: Button
var _status: Label
# chat (the main menu's debug path reads _list and _thread_status)
var _list: VBoxContainer
var _thread_status: Label
var _chat_text: TextEdit
var _chat_send: Button
var _chat_lock: Control


func _ready() -> void:
	theme = UITheme.get_theme()
	mouse_filter = Control.MOUSE_FILTER_STOP
	_supporter = preload("res://scripts/ui/steam_support.gd").available()
	_client = preload("res://scripts/ui/steam_support.gd").new()
	_client.name = "Client"
	add_child(_client)
	_client.sent.connect(_on_sent)
	_client.thread_loaded.connect(_on_thread_loaded)
	_client.channels_loaded.connect(_on_channels_loaded)
	add_theme_stylebox_override("panel", UITheme.window_box(22, UITheme.ACCENT))
	MonitorBox.animate(self)
	var vp: Vector2 = get_viewport_rect().size
	custom_minimum_size = Vector2(clampf(vp.x * 0.6, 820.0, 1000.0), clampf(vp.y * 0.74, 540.0, 700.0))
	_build()
	_poll = Timer.new()
	_poll.wait_time = float(SupportClient.config().get("poll_seconds", 12))
	_poll.timeout.connect(_on_poll)
	add_child(_poll)
	_poll.start()
	if OS.is_debug_build() and "--suppage=chat" in OS.get_cmdline_user_args():
		_last_page = "chat"   # debug screenshots of the chat tab
	_show_page(_last_page)
	_client.load_status(true)


## Opens the letter page ready for a crash report (topic: bug, a starter line).
func prepare_crash_report() -> void:
	_show_page("letter")
	_topic.select(0)
	_attach.button_pressed = true
	_text.text = Loc.t("SUP_CRASH_STARTER")
	_text.set_caret_line(_text.get_line_count() - 1)
	_text.set_caret_column(_text.get_line(_text.get_line_count() - 1).length())


func focus_first() -> void:
	if _page == "letter" and _text != null:
		_text.grab_focus()
	elif _page == "chat" and _chat_text != null:
		_chat_text.grab_focus()


func _build() -> void:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	add_child(col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	col.add_child(head)
	head.add_child(UITheme.window_title(Loc.t("SUP_TITLE")))
	if _supporter:
		var chip := PanelContainer.new()
		var chip_box := UITheme.sbox(Color(0.16, 0.04, 0.09, 0.9), 10, Color(UITheme.PINK, 0.7), 1, 10)
		chip_box.content_margin_left = 14.0
		chip_box.content_margin_right = 14.0
		chip_box.content_margin_top = 5.0
		chip_box.content_margin_bottom = 5.0
		chip.add_theme_stylebox_override("panel", chip_box)
		chip.add_child(_label(Loc.t("SUP_SUPPORTER"), 16, UITheme.PINK))
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head.add_child(chip)
	head.add_child(UITheme.close_key(_close))

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	col.add_child(tabs)
	for ch in CHANNELS:
		var b := _tab_button(ch)
		_tabs[ch] = b
		tabs.add_child(b)

	var body := MarginContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(body)
	_pages["letter"] = _build_letter_page()
	body.add_child(_pages["letter"])
	_pages["chat"] = _build_chat_page()
	body.add_child(_pages["chat"])
	_update_tabs()


func _tab_button(channel: String) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(240, 40)
	var accent: Color = UITheme.PINK if channel == "chat" else UITheme.ACCENT
	var bg := Color(0.20, 0.05, 0.11, 1.0) if channel == "chat" else Color(0.06, 0.22, 0.24, 1.0)
	b.add_theme_stylebox_override("pressed", UITheme.key_box(bg, accent, 2, 8, 0.6))
	b.mouse_entered.connect(func() -> void: Audio.play_sfx("hover"))
	b.pressed.connect(func() -> void:
		Audio.play_sfx("click")
		_show_page(channel))
	UITheme.animate_key(b)
	return b


## Tab captions, with the number of new replies on the tab that is not open.
func _update_tabs() -> void:
	for ch in CHANNELS:
		var b: Button = _tabs.get(ch, null)
		if b == null:
			continue
		var base := Loc.t("SUP_TAB_CHAT") if ch == "chat" else Loc.t("SUP_TAB_LETTER")
		var n: int = int(_unread.get(ch, 0))
		if n > 0 and ch != _page:
			b.text = "%s  ·  %d" % [base, n]
			b.add_theme_color_override("font_color", UITheme.PINK)
		else:
			b.text = base
			b.remove_theme_color_override("font_color")


## One message log: a framed, scrolling list with a centered note while it is empty.
func _make_log(channel: String, narrow: bool) -> Control:
	var frame := PanelContainer.new()
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.add_theme_stylebox_override("panel", UITheme.screen_box(Color(0.015, 0.04, 0.06, 0.85), Color(UITheme.BORDER, 0.4), 10, 24.0, 12.0))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	frame.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)
	var mid := CenterContainer.new()
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(mid)
	var note := _label("", 16, UITheme.TEXT_DIM)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size = Vector2(280.0 if narrow else 420.0, 0)
	mid.add_child(note)
	_logs[channel] = {"list": list, "scroll": scroll, "note": note, "last_id": 0, "seen": false,
		"base": "", "loading": false, "narrow": narrow}
	return frame


func _build_letter_page() -> Control:
	var page := HBoxContainer.new()
	page.add_theme_constant_override("separation", 18)

	# left: the player's letters and the developer's replies
	var hist := VBoxContainer.new()
	hist.add_theme_constant_override("separation", 8)
	hist.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hist.size_flags_stretch_ratio = 1.1
	page.add_child(hist)
	hist.add_child(_heading(Loc.t("SUP_LETTERS_HEAD")))
	hist.add_child(_make_log("letter", true))

	# right: a new letter
	var form := VBoxContainer.new()
	form.add_theme_constant_override("separation", 10)
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.custom_minimum_size.x = 370
	page.add_child(form)
	form.add_child(_heading(Loc.t("SUP_NEW_LETTER")))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	form.add_child(row)
	row.add_child(_label(Loc.t("SUP_TOPIC"), 16, UITheme.TEXT_DIM))
	_topic = OptionButton.new()
	_topic.custom_minimum_size = Vector2(0, 38)
	_topic.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for k in TOPICS:
		_topic.add_item(Loc.t(k))
	row.add_child(_topic)

	_name = LineEdit.new()
	_name.placeholder_text = Loc.t("SUP_NAME")
	_name.custom_minimum_size = Vector2(0, 38)
	_name.max_length = 40
	form.add_child(_name)

	_text = TextEdit.new()
	_text.placeholder_text = Loc.t("SUP_TEXT_HINT")
	_text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_text.custom_minimum_size = Vector2(0, 130)
	_text.add_theme_stylebox_override("normal", UITheme.screen_box(Color(0.015, 0.04, 0.06, 0.92), Color(UITheme.BORDER, 0.5), 12, 22.0, 10.0))
	_text.add_theme_stylebox_override("focus", UITheme.screen_box(Color(0.015, 0.05, 0.07, 0.95), Color(UITheme.ACCENT, 0.7), 12, 22.0, 10.0))
	_text.add_theme_font_size_override("font_size", 17)
	form.add_child(_text)

	_attach = CheckBox.new()
	_attach.text = Loc.t("SUP_ATTACH")
	_attach.button_pressed = true
	_attach.focus_mode = Control.FOCUS_NONE
	form.add_child(_attach)

	var note := _label(Loc.t("SUP_PRIVACY"), 13, UITheme.TEXT_DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	form.add_child(note)

	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 12)
	form.add_child(bottom)
	_status = _label("", 15, UITheme.TEXT_DIM)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bottom.add_child(_status)
	_send_btn = Button.new()
	_send_btn.text = Loc.t("SUP_SEND")
	_send_btn.custom_minimum_size = Vector2(170, 46)
	_send_btn.focus_mode = Control.FOCUS_NONE
	_send_btn.add_theme_stylebox_override("normal", UITheme.key_box(Color(0.06, 0.24, 0.24, 1.0), UITheme.ACCENT, 2, 10))
	_send_btn.add_theme_stylebox_override("hover", UITheme.key_box(Color(0.08, 0.32, 0.31, 1.0), UITheme.ACCENT, 2, 10, 0.9))
	_send_btn.add_theme_font_size_override("font_size", 19)
	_send_btn.mouse_entered.connect(func() -> void: Audio.play_sfx("hover"))
	_send_btn.pressed.connect(_send_letter)
	UITheme.animate_key(_send_btn, 0.9, true)
	bottom.add_child(_send_btn)
	return page


func _build_chat_page() -> Control:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 10)
	page.add_child(_make_log("chat", false))
	_list = _logs["chat"]["list"]

	# the line under the frame is only for errors
	_thread_status = _label("", 14, UITheme.WARN)
	_thread_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(_thread_status)

	if _supporter:
		if OS.has_feature("steam"):
			var notice := _label(Loc.t("SUP_STEAM_NOTICE"), 14, UITheme.TEXT_DIM)
			notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			page.add_child(notice)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		page.add_child(row)
		_chat_text = TextEdit.new()
		_chat_text.placeholder_text = Loc.t("SUP_CHAT_HINT")
		_chat_text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
		_chat_text.custom_minimum_size = Vector2(0, 64)
		_chat_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_chat_text.add_theme_stylebox_override("normal", UITheme.screen_box(Color(0.015, 0.04, 0.06, 0.92), Color(UITheme.PINK, 0.5), 10, 0.0, 8.0))
		_chat_text.add_theme_stylebox_override("focus", UITheme.screen_box(Color(0.015, 0.05, 0.07, 0.95), Color(UITheme.PINK, 0.8), 10, 0.0, 8.0))
		_chat_text.gui_input.connect(_on_chat_key)
		row.add_child(_chat_text)
		_chat_send = Button.new()
		_chat_send.text = Loc.t("SUP_SEND")
		_chat_send.custom_minimum_size = Vector2(150, 64)
		_chat_send.focus_mode = Control.FOCUS_NONE
		_chat_send.add_theme_stylebox_override("normal", UITheme.key_box(Color(0.22, 0.05, 0.12, 1.0), UITheme.PINK, 2, 10))
		_chat_send.add_theme_stylebox_override("hover", UITheme.key_box(Color(0.30, 0.07, 0.16, 1.0), UITheme.PINK, 2, 10, 0.9))
		_chat_send.mouse_entered.connect(func() -> void: Audio.play_sfx("hover"))
		_chat_send.pressed.connect(_send_chat)
		UITheme.animate_key(_chat_send, 0.9, true)
		row.add_child(_chat_send)
	else:
		# shown under an old chat history; while the log is empty the same words sit inside the frame
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UITheme.sbox(Color(0.16, 0.04, 0.09, 0.55), 10, Color(UITheme.PINK, 0.5), 1, 12))
		var lock := _label(Loc.t("SUP_LOCKED"), 15, Color(1.0, 0.84, 0.88))
		lock.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		card.add_child(lock)
		card.visible = false
		page.add_child(card)
		_chat_lock = card
	return page


func _show_page(page: String) -> void:
	if page == "thread":
		page = "chat"   # the old name of the second tab (the main menu's debug path still uses it)
	if not CHANNELS.has(page):
		page = "letter"
	var changed := page != _page
	_page = page
	_last_page = page
	for ch in CHANNELS:
		var pc: Control = _pages.get(ch, null)
		if pc != null:
			pc.visible = ch == page
		var tb: Button = _tabs.get(ch, null)
		if tb != null:
			tb.set_pressed_no_signal(ch == page)
	if changed:
		UIMotion.refresh(_pages.get(page, null))
	_unread[page] = 0
	_update_tabs()
	if not SupportClient.is_configured():
		_set_note(page, Loc.t("SUP_NOT_CONFIGURED"), false)
	elif _log_size(page) == 0:
		_set_note(page, Loc.t("SUP_LOADING"), true)
	_client.load_thread(page, _last_id(page))
	focus_first.call_deferred()


func _on_poll() -> void:
	_client.load_thread(_page, _last_id(_page))
	_client.load_status(true)


func _last_id(channel: String) -> int:
	var lg: Dictionary = _logs.get(channel, {})
	return int(lg.get("last_id", 0))


func _log_size(channel: String) -> int:
	var lg: Dictionary = _logs.get(channel, {})
	var list: VBoxContainer = lg.get("list", null)
	return list.get_child_count() if list != null else 0


## The state shown inside an empty log frame; `loading` adds the slowly pulsing dots.
func _set_note(channel: String, text: String, loading: bool) -> void:
	var lg: Dictionary = _logs.get(channel, {})
	if lg.is_empty():
		return
	var base := text.trim_suffix("…").trim_suffix("...") if loading else text
	lg["loading"] = loading
	lg["base"] = base
	var note: Label = lg.get("note", null)
	if note != null:
		note.text = base + ("…" if loading else "")
		note.visible = _log_size(channel) == 0 and text != ""


## What an empty log says, and the chat lock card under an old chat history.
func _refresh_note(channel: String) -> void:
	var empty := _log_size(channel) == 0
	if channel == "chat" and _chat_lock != null:
		_chat_lock.visible = not empty
	if not empty:
		_set_note(channel, "", false)
	elif channel == "letter":
		_set_note(channel, Loc.t("SUP_LETTERS_EMPTY"), false)
	elif _supporter:
		_set_note(channel, Loc.t("SUP_CHAT_EMPTY"), false)
	else:
		_set_note(channel, Loc.t("SUP_LOCKED"), false)


func _process(_delta: float) -> void:
	var lg: Dictionary = _logs.get(_page, {})
	if lg.is_empty() or not bool(lg.get("loading", false)):
		return
	var note: Label = lg.get("note", null)
	if note == null or not note.is_visible_in_tree() or UIMotion.reduced():
		return
	var base: String = str(lg.get("base", ""))
	var n := int(Time.get_ticks_msec() / 380) % 4
	var dots := ".".repeat(n) + " ".repeat(3 - n)
	if note.text != base + dots:
		note.text = base + dots


# ------------------------------------------------------------------ sending

func _send_letter() -> void:
	if _sending:
		return
	var text := _text.text.strip_edges()
	if text.length() < 2:
		_set_status(Loc.t("SUP_EMPTY_TEXT"), UITheme.WARN)
		return
	if not SupportClient.is_configured():
		_set_status(Loc.t("SUP_NOT_CONFIGURED"), UITheme.WARN)
		return
	_sending = true
	_send_btn.disabled = true
	_set_status(Loc.t("SUP_SENDING"), UITheme.TEXT_DIM)
	_client.send("letter", TOPIC_IDS[clampi(_topic.selected, 0, TOPIC_IDS.size() - 1)], text, _name.text.strip_edges(), _attach.button_pressed)


func _send_chat() -> void:
	if _sending or _chat_text == null:
		return
	var text := _chat_text.text.strip_edges()
	if text.length() < 2:
		return
	if not SupportClient.is_configured():
		_set_note("chat", Loc.t("SUP_NOT_CONFIGURED"), false)
		return
	_sending = true
	if _chat_send != null:
		_chat_send.disabled = true
	_client.send("chat", "", text, "", false)


func _on_chat_key(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo and k.keycode in [KEY_ENTER, KEY_KP_ENTER] and not k.shift_pressed:
		_chat_text.accept_event()
		_send_chat()


func _on_sent(channel: String, ok: bool, err: String) -> void:
	_sending = false
	if _send_btn != null:
		_send_btn.disabled = false
	if _chat_send != null:
		_chat_send.disabled = false
	if not ok:
		var msg := _error_text(err, channel)
		if channel == "letter":
			_set_status(msg, UITheme.BAD)
		elif _thread_status != null:
			_thread_status.text = msg
		Audio.play_sfx("error")
		return
	Audio.play_sfx("letter_send")   # a letter or a chat message is on its way
	if channel == "letter":
		if _text != null:
			_text.text = ""
		_set_status(Loc.t("SUP_SENT"), UITheme.GOOD)
	else:
		if _chat_text != null:
			_chat_text.text = ""
		if _thread_status != null:
			_thread_status.text = ""
	_client.load_thread(channel, _last_id(channel))


func _error_text(err: String, channel: String = "letter") -> String:
	match err:
		"not_configured":
			return Loc.t("SUP_NOT_CONFIGURED")
		"rate_limited":
			return Loc.t("SUP_RATE_CHAT") if channel == "chat" else Loc.t("SUP_RATE")
		"offline":
			return Loc.t("SUP_OFFLINE")
		"steam_unavailable":
			return Loc.t("SUP_STEAM_RETRY")
		"not_supporter":
			return Loc.t("SUP_NOT_SUPPORTER")
		"too_long":
			return Loc.t("SUP_TOO_LONG")
	return Loc.t("SUP_ERROR", [err])


func _load_error_text(err: String) -> String:
	if err == "offline" or err == "not_configured":
		return _error_text(err)
	return Loc.t("SUP_LOAD_ERROR", [err])


func _set_status(text: String, color: Color) -> void:
	if _status == null:
		return
	_status.text = text
	_status.add_theme_color_override("font_color", color)


# ------------------------------------------------------------------ the logs

func _on_thread_loaded(channel: String, ok: bool, messages: Array, err: String) -> void:
	if not _logs.has(channel):
		return
	var lg: Dictionary = _logs[channel]
	if not ok:
		if err == "not_configured":
			_set_note(channel, Loc.t("SUP_NOT_CONFIGURED"), false)
		elif channel == "chat" and _thread_status != null:
			_set_note(channel, "", false)
			_thread_status.text = _load_error_text(err)
		else:
			_set_note(channel, _load_error_text(err), false)
		return
	if channel == "chat" and _thread_status != null:
		_thread_status.text = ""
	var list: VBoxContainer = lg.get("list", null)
	if list == null:
		return
	var last_id: int = int(lg.get("last_id", 0))
	var narrow: bool = bool(lg.get("narrow", false))
	var added := false
	var replied := false
	for m in messages:
		if typeof(m) != TYPE_DICTIONARY:
			continue
		var md: Dictionary = m
		var mid: int = int(md.get("id", 0))
		if mid <= last_id:
			continue
		last_id = mid
		list.add_child(_bubble(md, narrow))
		added = true
		if str(md.get("sender", "")) != "player":
			replied = true
	lg["last_id"] = last_id
	# the developer answered while the window is open: one chime per poll (the history that loads
	# when the window opens stays quiet; the menu's own status check has already chimed for it)
	if replied and bool(lg.get("seen", false)):
		Audio.play_sfx("support_reply")
	lg["seen"] = true
	_refresh_note(channel)
	if OS.is_debug_build() and "--menupanel=support_send" in OS.get_cmdline_user_args():
		# tools/qa.py reads these: each tab must show only the messages of its own channel
		print("SUPTEST log ", channel, " bubbles=", list.get_child_count())
	if added:
		if not is_inside_tree():
			return
		await get_tree().process_frame
		var scroll: ScrollContainer = lg.get("scroll", null)
		if scroll != null and is_instance_valid(scroll):
			scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value)


## New replies in the tab that is not open: a number on that tab, and one chime when it grows.
func _on_channels_loaded(per: Dictionary) -> void:
	var rose := false
	for ch in CHANNELS:
		if ch == _page:
			continue   # the open tab is being read right now
		var n: int = int(per.get(ch, 0))
		if n > int(_unread.get(ch, 0)) and _status_seen:
			rose = true
		_unread[ch] = n
	_status_seen = true
	if rose:
		Audio.play_sfx("support_reply")
	_update_tabs()


func _bubble(m: Dictionary, narrow: bool) -> Control:
	var mine := str(m.get("sender", "")) == "player"
	var row := HBoxContainer.new()
	var gap := Control.new()
	gap.custom_minimum_size.x = 40 if narrow else 80
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var bubble := PanelContainer.new()
	var accent: Color = UITheme.ACCENT if mine else UITheme.PINK
	var bg := Color(0.03, 0.12, 0.13, 0.92) if mine else Color(0.16, 0.04, 0.09, 0.92)
	bubble.add_theme_stylebox_override("panel", UITheme.sbox(bg, 10, Color(accent, 0.6), 1, 12))
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 4)
	bubble.add_child(inner)
	var who := Loc.t("SUP_YOU") if mine else Loc.t("SUP_DEV")
	var topic := str(m.get("topic", ""))
	if topic != "" and TOPIC_IDS.has(topic):
		who += " · " + Loc.t(TOPICS[TOPIC_IDS.find(topic)])
	var head := _label(who + "   " + _when(int(m.get("ts", 0))), 13, Color(accent, 0.9))
	inner.add_child(head)
	var text := _label(str(m.get("text", "")), 16, UITheme.TEXT)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var font: Font = UITheme.font(500)
	var widest := 0.0
	for line in text.text.split("\n"):
		widest = maxf(widest, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x)
	text.custom_minimum_size.x = clampf(widest + 6.0, 150.0, 300.0 if narrow else 520.0)
	inner.add_child(text)
	if mine:
		row.add_child(gap)
		row.add_child(bubble)
	else:
		row.add_child(bubble)
		row.add_child(gap)
	return row


func _when(ts_ms: int) -> String:
	if ts_ms <= 0:
		return ""
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var d := Time.get_datetime_dict_from_unix_time(int(ts_ms / 1000) + bias)
	return "%02d.%02d %02d:%02d" % [d.day, d.month, d.hour, d.minute]


# ------------------------------------------------------------------ closing

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()   # before closing: afterwards the viewport is gone
		_close()


## No sound here: the owner (main menu, pause menu) closes the window with UIMotion.close, which
## plays panel_close once (× and Esc alike).
func _close() -> void:
	closed.emit()


func _heading(text: String) -> Label:
	var l := _label(text, 15, Color(UITheme.TEXT_DIM, 0.95))
	l.add_theme_font_override("font", UITheme.font(700))
	return l


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l
