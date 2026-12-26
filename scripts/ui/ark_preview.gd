extends Control
## Small route in the settings window. It follows the accessibility toggles immediately,
## even when the real simulation is paused or there is no run yet.
const LINKS := [[0, 1], [0, 2], [2, 3], [0, 4], [4, 5], [5, 6], [4, 7], [7, 8], [5, 9], [9, 10], [10, 11], [11, 12]]
const POINTS := [
	Vector2(0.34, 0.50), Vector2(0.12, 0.50), Vector2(0.34, 0.19), Vector2(0.12, 0.19),
	Vector2(0.58, 0.50), Vector2(0.80, 0.50), Vector2(0.91, 0.50), Vector2(0.58, 0.19),
	Vector2(0.80, 0.19), Vector2(0.80, 0.81), Vector2(0.58, 0.81), Vector2(0.34, 0.81), Vector2(0.12, 0.81)
]
const ORGANS := {
	0: ["heart", 0.43], 3: ["mast_cell", 0.27], 6: ["lung", 0.36],
	8: ["gut", 0.30], 10: ["mast_cell", 0.25], 12: ["liver", 0.27]
}
var _phase := 0.0
var _strong := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(450, 236)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	Game.settings_changed.connect(_settings)
	_settings()


func _settings() -> void:
	_strong = bool(Game.settings.get("high_contrast", false))
	set_process(not UIMotion.reduced())
	queue_redraw()


func _process(delta: float) -> void:
	_phase = fposmod(_phase + delta * 1.12, 1.0)
	queue_redraw()


func _draw() -> void:
	var box := Rect2(Vector2.ZERO, size)
	var dark := Color("#03061a") if _strong else Color("#101938")
	draw_rect(box, dark)
	var pitch: float = size.y / 8.0
	var grid := Color(0.5, 0.85, 1.0, 0.13 if _strong else 0.055)
	for i in range(1, int(ceilf(size.x / pitch))):
		draw_line(Vector2(i * pitch, 0), Vector2(i * pitch, size.y), grid)
	for i in range(1, 8):
		draw_line(Vector2(0, i * pitch), Vector2(size.x, i * pitch), grid)
	draw_rect(box, Color(ArkArt.AQUA, 0.37), false, 2.0)
	var vessel := Color("#ff4d75") if _strong else Color("#d45986")
	var glint := Color("#fff8db") if _strong else Color("#ffadbc")
	var blink := pow(maxf(0.0, 1.0 - _phase * 3.6), 2.0)
	for path in LINKS:
		var a: Vector2 = size * POINTS[path[0]]
		var b: Vector2 = size * POINTS[path[1]]
		draw_line(a, b, Color(vessel, 0.14), 17.0, true)
		draw_line(a, b, vessel, 9.0 if _strong else 7.5, true)
		draw_line(a, b, glint, 3.2, true)
		var t := a.lerp(b, _phase)
		draw_circle(t, 4.3, Color("#fff2cf"), true, -1.0, true)
	for i in POINTS.size():
		var pos: Vector2 = POINTS[i] * size
		if not ORGANS.has(i):
			draw_circle(pos, 7.1, vessel, true, -1.0, true)
			draw_circle(pos, 4.5, glint, true, -1.0, true)
			continue
		var r: float = minf(size.y, size.x * 0.57) * float(ORGANS[i][1]) * 0.5
		if i == 0:
			r *= 1.0 + 0.09 * blink
		var sprite := ArkArt.icon(str(ORGANS[i][0]))
		if sprite:
			draw_circle(pos, r * 0.92, Color("#30204b"), true, -1, true)
			if _strong:
				draw_circle(pos, r * 0.96, ArkArt.AQUA, false, 2.0, true)
			draw_texture_rect(sprite, Rect2(pos - Vector2.ONE * r, Vector2.ONE * r * 2.0), false)
