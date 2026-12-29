class_name SavedMap
extends Control
## A non-interactive miniature built from the cells that were actually saved.
## Keep this separate from live tactical sensors. No world, timers or RNG here.

const PLATE := [Color("#071421"), Color("#21506a"), Color("#e6b866"), Color("#71304c"), Color("#506182")]
var _tissue: Texture2D
var _routes := PackedVector2Array()
var _arteries := PackedVector2Array()
var _marks: Array[Dictionary] = []
var _enemies := PackedVector2Array()
var _blocked := PackedVector2Array()
var _breaches := PackedVector2Array()


func show_run(d: Dictionary) -> void:
	var w := int(d.w)
	var h := int(d.h)
	var tissue := Marshalls.base64_to_raw(d.tissue)
	var vessel := Marshalls.base64_to_raw(d.vessel)
	var closed := Marshalls.base64_to_raw(d.valve_closed)
	var infection := Marshalls.base64_to_raw(d.infection).to_float32_array()
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	_routes.clear()
	_arteries.clear()
	_marks.clear()
	_enemies.clear()
	_blocked.clear()
	_breaches.clear()
	for y in h:
		for x in w:
			var i := y * w + x
			var c: Color = PLATE[tissue[i]]
			if tissue[i] != Grid.T_VOID:
				c = c.lerp(Color("#f53590"), clampf(infection[i], 0.0, 0.9))
				c = c.darkened(0.06 * ((x + y) % 2))
				if x == 0 or y == 0 or x == w - 1 or y == h - 1 or not tissue[i - 1] or not tissue[i + 1] or not tissue[i - w] or not tissue[i + w]:
					c = c.lerp(Color("#68d2ea"), 0.36)
			if vessel[i]:
				var p := Vector2(x, y) + Vector2.ONE * 0.5
				c = UITheme.PINK if vessel[i] == Grid.V_ARTERY else Color("#459aa8")
				for step: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN]:
					if x + step.x < w and y + step.y < h and vessel[i + step.x + step.y * w]:
						var line := _arteries if vessel[i] == Grid.V_ARTERY else _routes
						line.append(p)
						line.append(p + Vector2(step))
				if closed[i]:
					_blocked.append(p)
			img.set_pixel(x, y, c)
	_tissue = ImageTexture.create_from_image(img)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	for o: Dictionary in d.organs:
		var s: Array = Defs.organ(o.def).get("size", [1, 1])
		var pos := Vector2(o.x, o.y) + Vector2(s[0], s[1]) * 0.5
		var m := {"p": pos, "icon": ArkArt.icon(o.def), "id": o.def, "size": maxf(float(s[0]), float(s[1]))}
		if o.def == "heart":
			_marks.append(m)
		else:
			_marks.push_front(m)
	for enemy in d.get("systems", {}).get("enemies", []):
		_enemies.append(Vector2(enemy.get("x", 0), enemy.get("y", 0)) / Grid.CELL)
	for b in d.get("breaches", []):
		_breaches.append(Vector2(b[0], b[1]) + Vector2.ONE * 0.5)
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#071421"))
	if _tissue == null:
		return
	var unit := minf((size.x - 20.0) / _tissue.get_width(), (size.y - 20.0) / _tissue.get_height())
	var extent := _tissue.get_size() * unit
	var offset := (size - extent) * 0.5
	draw_texture_rect(_tissue, Rect2(offset, extent), false)
	draw_set_transform(offset, 0.0, Vector2.ONE * unit)
	if not _routes.is_empty():
		draw_multiline(_routes, UITheme.ACCENT, 0.46, true)
	if not _arteries.is_empty():
		draw_multiline(_arteries, Color("#ffe4d5"), 0.5, true)
	for p in _blocked:
		draw_circle(p, 0.64, UITheme.AMBER, true, -1.0, true)
	for p in _breaches:
		draw_arc(p, 0.78, 0.0, TAU, 16, UITheme.PINK, 0.24, true)
	for m in _marks:
		var heart: bool = m.id == "heart"
		if m.id == "membrane":
			draw_rect(Rect2(m.p - Vector2.ONE * 0.47, Vector2.ONE * 0.94), Color("#acbada"))
			continue
		var radius := 2.45 if heart else maxf(1.0, float(m.size) * 0.59)
		var color := UITheme.PINK if heart else UITheme.ACCENT
		draw_circle(m.p, radius, ArkArt.INK, true, -1.0, true)
		draw_arc(m.p, radius, 0, TAU, 32, color, 0.14, true)
		if m.icon != null:
			draw_texture_rect(m.icon, Rect2(m.p - Vector2.ONE * radius, Vector2.ONE * 2.0 * radius), false)
	for p in _enemies:
		draw_circle(p, 0.6, Color("#510928"), true, -1.0, true)
		draw_circle(p, 0.43, Color("#ff5990"), true, -1.0, true)
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
	draw_rect(Rect2(Vector2.ZERO, size), UITheme.BORDER, false, 1.0)
