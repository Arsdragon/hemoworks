extends Control
## A small oscilloscope in the modal lab, sampled directly from the two
## Blender shape tracks in Life. Drawing this never advances the animation.
var samples := PackedVector2Array()
var phase := 0.0
var tint := Color.WHITE
var tall := false
var _chart := Rect2()
var _first := PackedVector2Array()
var _second := PackedVector2Array()
var _quiet := false


func read_clip(player: AnimationPlayer, color: Color) -> void:
	tint = color
	_quiet = UIMotion.reduced()
	samples.clear()
	if player != null and player.has_animation("Life"):
		var clip := player.get_animation("Life")
		var tracks: Array[int] = []
		for i in clip.get_track_count():
			if clip.track_get_type(i) == Animation.TYPE_BLEND_SHAPE:
				tracks.append(i)
		if tracks.size() >= 2:
			var frames := maxi(1, roundi(clip.length * 24.0))
			for i in range(frames + 1):
				var t := clip.length * float(i) / float(frames)
				samples.append(Vector2(clip.blend_shape_track_interpolate(tracks[0], t),
						clip.blend_shape_track_interpolate(tracks[1], t)).clamp(Vector2.ZERO, Vector2.ONE))
	arrange(tall)


func arrange(portrait: bool) -> void:
	tall = portrait
	_chart = Rect2(205, size.y - (134 if tall else 156), size.x - 395, 24)
	_first.clear()
	_second.clear()
	if samples.size() > 1:
		for i in samples.size():
			var x := _chart.position.x + _chart.size.x * float(i) / float(samples.size() - 1)
			_first.append(Vector2(x, _chart.end.y - samples[i].x * _chart.size.y))
			_second.append(Vector2(x, _chart.end.y - samples[i].y * _chart.size.y))
	queue_redraw()


func scrub(value: float) -> void:
	if not is_equal_approx(phase, value):
		phase = clampf(value, 0.0, 1.0)
		queue_redraw()


func _draw() -> void:
	if size.x < 400.0 or size.y < 300.0:
		return
	var position_f := phase * maxf(0.0, samples.size() - 1.0)
	var i := floori(position_f)
	var weights := Vector2.ZERO
	if not samples.is_empty():
		weights = samples[i].lerp(samples[mini(i + 1, samples.size() - 1)], position_f - i)
	var pulse := 0.0 if _quiet else (weights.x * .64 + weights.y * .36)
	var box := Rect2(Vector2.ZERO, size)
	var ci := get_canvas_item()
	var lip := LivingRim.outline(box, 23.0, .6 + pulse * 1.3, 1.4)
	draw_polyline(LivingRim.close_loop(lip), Color(tint, .065 + .038 * pulse), 11.0, true)
	LivingRim.shade(ci, box, lip, Color("#0c1a31f5").lerp(Color(tint, .96), .093), Color("#050e21f5"))
	LivingRim.draw(ci, box, lip, tint, .6 + pulse * 1.3, 3.5, .28 + pulse * .18)
	var sep := 103.0 if tall else 192.0
	draw_line(Vector2(30, sep), Vector2(size.x - 30, sep), Color(tint, .22), 1.3, true)
	if samples.size() < 2:
		return
	for k in 5:
		var step_x := _chart.position.x + _chart.size.x * k * .25
		draw_line(Vector2(step_x, _chart.position.y), Vector2(step_x, _chart.end.y), Color(tint, .15), 1.0, true)
	var warm := Color("#ffa0b1") if tint.g > .8 else Color("#81ecec")
	draw_polyline(_second, Color(warm, .72), 1.8, true)
	draw_polyline(_first, Color(tint, .96), 2.15, true)
	var x := _chart.position.x + _chart.size.x * phase
	draw_line(Vector2(x, _chart.position.y - 3), Vector2(x, _chart.end.y + 3), Color(Color.WHITE, .73), 1.5, true)
	for channel in 2:
		var mark := Vector2(x, _chart.end.y - weights[channel] * _chart.size.y)
		draw_circle(mark, 4.1, Color("#06112b"), true, -1.0, true)
		draw_circle(mark, 2.7, tint if channel == 0 else warm, true, -1.0, true)
