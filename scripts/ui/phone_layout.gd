class_name PhoneLayout
extends RefCounted
## The scene and its camera keep their coordinates. Only the presentation
## of touch controls changes when Godot expands the viewport on rotation.

static func portrait(screen: Vector2) -> bool:
	return screen.y > screen.x

static func usable(view: Viewport) -> Rect2:
	var screen := view.get_visible_rect()
	if OS.has_feature("android") or OS.has_feature("ios"):
		var pixels := Rect2(DisplayServer.get_display_safe_area())
		if pixels.has_area():
			var safe := screen.intersection(view.get_screen_transform().affine_inverse() * pixels)
			if safe.size.x > screen.size.x * 0.72 and safe.size.y > screen.size.y * 0.72:
				return safe
	return screen

## Godot normally rasterizes letters at the canvas stretch ratio. In an
## upright viewport that can be 0.3 even though individual controls are
## magnified again. Render the font at the final scale to keep it legible.
static func type_scale(view: Viewport, tall: bool) -> void:
	var ratio := view.get_screen_transform().get_scale().x
	var target := clampf(ratio * 2.6, 1.0, 3.0) if tall else 0.0
	if not is_equal_approx(view.oversampling_override, target):
		view.oversampling_override = target

## A window may be larger than its portrait counterpart in one direction.
## Keep its centre under the same point during a live orientation change.
static func sheet(panel: Control, size: Vector2, tall: bool) -> void:
	var area := usable(panel.get_viewport())
	var zoom := minf((area.size.x - 86.0) / size.x, (area.size.y - 85.0) / size.y)
	panel.size = size
	panel.pivot_offset = size * 0.5
	panel.position = area.get_center() - panel.pivot_offset
	panel.scale = Vector2.ONE * (zoom if tall else minf(1.0, zoom))

## Dialog animations scale the child, so fit its parent around the same
## centre to keep taps, focus and opening transitions aligned.
static func dialog(center: Control, panel: Control) -> void:
	var size := center.get_viewport_rect().size
	var area := usable(center.get_viewport())
	var zoom := 1.0
	if portrait(size):
		var need := panel.get_combined_minimum_size().max(panel.size)
		if need.x > 0.0 and need.y > 0.0:
			zoom = minf(2.66, minf((area.size.x - 100) / need.x, (area.size.y - 115) / need.y))
	center.pivot_offset = center.size * 0.5
	center.scale = Vector2.ONE * zoom

static func fit_menu(menu) -> void:
	var screen: Vector2 = menu.get_viewport_rect().size
	var area := usable(menu.get_viewport())
	var tall := portrait(screen)
	type_scale(menu.get_viewport(), tall)
	for b: Button in menu._buttons:
		if b.get_parent() == menu._main_col:
			b.size_flags_horizontal = Control.SIZE_FILL if tall else Control.SIZE_SHRINK_BEGIN
		else:
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL if tall else Control.SIZE_SHRINK_BEGIN
	var col: VBoxContainer = menu._main_col
	var tag: Label = menu._version_label
	if menu._entrance_tw != null and menu._entrance_tw.is_valid():
		menu._finish_entrance()
		if not menu._panel_open:
			col.modulate.a = 1.0
	var factor := 1.0
	var height := 838.0
	var y := 30.0
	var x := 76.0 + area.position.x
	if tall:
		height = maxf(640.0, col.get_combined_minimum_size().y)
		factor = minf(2.80, minf((area.size.x - 234) / 418.0, (area.size.y - 110) * 0.72 / height))
		y = area.position.y + (area.size.y - height * factor - 60) * 0.85
		x = area.get_center().x - maxf(col.get_combined_minimum_size().x, 418) * factor * 0.5
	# Size is computed below on every rotation, so use a fixed top anchor.
	col.anchor_bottom = 0.0
	col.position = Vector2(roundf(x), roundf(y))
	col.size = Vector2(418.0, height if tall else screen.y - 62)
	col.scale = Vector2.ONE * factor
	menu._col_x = col.position.x
	menu._subtitle.size_flags_horizontal = Control.SIZE_SHRINK_CENTER if tall else Control.SIZE_SHRINK_BEGIN
	if menu._logo_inset != null:
		menu._logo_inset.add_theme_constant_override("margin_left", 0 if tall else -31)
	if menu._art != null:
		menu._art.anchor_bottom = 0.0 if tall else 1.0
		menu._art.offset_bottom = minf(screen.y * 0.71, col.position.y + 213.0 * factor) if tall else 0.0
		menu._art_mat.set_shader_parameter("portrait", tall)
	tag.pivot_offset = tag.size
	tag.scale = Vector2.ONE * (minf(2.1, factor) if tall else 1.0)
	tag.position = area.end - tag.size - Vector2(20, 16)
	if menu._center.get_child_count() > 0:
		dialog(menu._center, menu._center.get_child(0))

static func fit_hud(hud) -> void:
	var screen: Vector2 = hud.get_viewport().get_visible_rect().size
	var area := usable(hud.get_viewport())
	var tall := portrait(screen)
	type_scale(hud.get_viewport(), tall)
	var factor := minf((area.size.x - 48.0) / 706.0, clampf(area.size.y / 1350.0, 1.42, 2.19)) if tall else 1.0
	var left := area.position.x + (24.0 if tall else 14.0)
	var top := area.position.y + (22.0 if tall else 10.0)
	var width := floorf((area.size.x - 48.0) / factor)
	var channel: PanelContainer = hud._vitals_panel
	var grid: GridContainer = hud._vitals_grid
	grid.columns = 3 if tall else 6
	# Three columns share the available width. Keep the pulse channel wider.
	for c: Control in grid.get_children():
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL if tall and c.get_index() % 3 != 0 else Control.SIZE_FILL
	channel.scale = Vector2.ONE * factor
	channel.position = Vector2(left if tall else left + 268.0, top)
	channel.size = Vector2(width, 232) if tall else Vector2(1208, 111)
	var line := top + (maxf(232.0, grid.get_combined_minimum_size().y) + 12.0) * factor
	var wave: VBoxContainer = hud._wave_stack
	var ability: PanelContainer = hud._ability_box
	var menu: Button = hud.touch.menu
	var forecast: Button = hud.scope.strip if hud.scope != null else null
	var tools := wave.get_parent() as Control
	var col_width := floorf((width - 12) * 0.49)
	var second := left + factor * (col_width + 12)
	var spare := width - col_width - 12
	# The forecast belongs in the second column under the ability buttons.
	# Keep these controls below the dimmer and all modal windows in z order.
	if tall and ability.get_parent() == wave:
		ability.reparent(tools, false)
		tools.move_child(ability, wave.get_index() + 1)
		if forecast != null:
			forecast.reparent(tools, false)
			tools.move_child(forecast, wave.get_index() + 2)
	elif not tall and ability.get_parent() != wave:
		ability.reparent(wave, false)
		if forecast != null:
			var host: Control = hud._call_wave_button.get_parent()
			forecast.reparent(host, false)
			host.move_child(forecast, hud._call_wave_button.get_index())
	wave.position = Vector2(left, line if tall else top)
	wave.scale = Vector2.ONE * factor
	wave.size = Vector2(col_width, 0) if tall else Vector2(256, 0)
	ability.scale = Vector2.ONE * factor
	menu.scale = Vector2.ONE * factor
	if forecast != null:
		forecast.scale = Vector2.ONE * factor
	var message_y := area.position.y + 126.0
	if tall:
		ability.position = Vector2(second, line)
		ability.size = Vector2(spare - 96, 108)
		menu.position = Vector2(second + (spare - 84) * factor, line + 12 * factor)
		if forecast != null:
			forecast.position = Vector2(second, line + 120.0 * factor)
			forecast.size = Vector2(spare, 85)
		var lower := 205.0 if forecast != null and forecast.visible else 108.0
		message_y = line + (maxf(lower, wave.get_combined_minimum_size().y) + 12.0) * factor
	else:
		menu.position = Vector2(area.end.x - 98, top + 2)
		wave.queue_sort()
	_messages(hud, area, message_y, factor, tall)
	var bottom: float = hud.touch.fit_dock(tall, area, factor)
	_bottom(hud, area, bottom, factor, tall)
	dialog(hud._menu_panel.get_parent(), hud._menu_panel)

static func _messages(hud, area: Rect2, y: float, factor: float, tall: bool) -> void:
	var goal: PanelContainer = hud._goal_panel
	var msg_scale := minf(factor, (area.size.x - 65.0) / 770.0)
	goal.pivot_offset = Vector2(385, 0)
	goal.position.y = y
	goal.scale = Vector2.ONE * msg_scale
	var warning_y := y + ((goal.size.y + 11.0) * msg_scale if goal.visible else 7.0)
	hud._target_top = warning_y
	var chip: PanelContainer = hud._countdown_chip
	chip.pivot_offset = Vector2(118, 0)
	chip.scale = Vector2.ONE * msg_scale
	chip.position.y = warning_y if tall else 160.0
	if hud.scope != null:
		var target: Button = hud.scope.target
		target.pivot_offset = Vector2(243, 0)
		target.scale = Vector2.ONE * msg_scale
		target.position.y = warning_y
	var banner: PanelContainer = hud._wave_banner
	hud._banner_target_y = warning_y if tall else maxf(warning_y, 132.0)
	hud._banner_zoom = msg_scale
	banner.pivot_offset = Vector2(240, 0)
	banner.scale = Vector2.ONE * msg_scale
	banner.position.y = hud._banner_target_y
	var toasts: VBoxContainer = hud._toast_box
	toasts.pivot_offset = Vector2(326, 0)
	toasts.scale = Vector2.ONE * (minf(1.62, factor) if tall else 1.0)
	toasts.position = Vector2(area.end.x - 348, (warning_y + msg_scale * 86.0) if tall else 132.0)

static func _bottom(hud, area: Rect2, bottom: float, factor: float, tall: bool) -> void:
	var side := minf(1.93, factor) if tall else 1.0
	var evo = hud._evolution_panel()
	if evo != null and evo._btn != null:
		var button: Button = evo._btn
		button.scale = Vector2.ONE * side
		button.pivot_offset = button.size
		button.position = Vector2(area.end.x - (24 if tall else 16), bottom if tall else area.end.y - 16) - button.size
	var inspector: PanelContainer = hud._inspector_panel
	inspector.scale = Vector2.ONE * side
	var edge := bottom - 82.0 * side if tall else area.end.y - 118.0
	inspector.position = Vector2(area.end.x - (24 if tall else 16), edge) - inspector.size
	inspector.pivot_offset = inspector.size
	if hud.tactical != null:
		hud.tactical.fit_radar(area, bottom, side, tall)
	var tutorial := hud.get_parent().get_node_or_null("Tutorial") as Node
	if tutorial != null and tutorial.get("_card") != null:
		var card: PanelContainer = tutorial.get("_card")
		card.scale = Vector2.ONE * side
		card.offset_top = (bottom if tall else area.end.y - 118.0) - hud._root.size.y
		card.offset_bottom = card.offset_top
		card.pivot_offset = Vector2(0, card.size.y)
