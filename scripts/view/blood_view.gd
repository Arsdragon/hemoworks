class_name BloodView
extends Node2D
## Draws blood-borne pathogens riding the vessels.

var sim: Sim

func setup(s: Sim) -> void:
	sim = s

func _process(_d: float) -> void:
	queue_redraw()

func _draw() -> void:
	if not Sim.PROFILE:
		_prof_draw()
		return
	var __t := Time.get_ticks_usec()
	_prof_draw()
	Sim.prof["  frame:blood_view.gd._draw"] = int(Sim.prof.get("  frame:blood_view.gd._draw", 0)) + Time.get_ticks_usec() - __t

var _tex: ImageTexture

## A soft 5-spike violet virion baked once into a small texture (cheap to draw hundreds per frame).
func _virion() -> ImageTexture:
	if _tex != null:
		return _tex
	var n := 24
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var c := Vector2(n, n) * 0.5
	for y in n:
		for x in n:
			var d := Vector2(x + 0.5, y + 0.5) - c
			var r := d.length()
			var a := d.angle()
			var edge := lerpf(4.6, 10.5, pow(0.5 + 0.5 * cos(a * 5.0), 3.0))
			var cov := clampf(edge - r + 0.5, 0.0, 1.0)
			if cov <= 0.0:
				continue
			var col := Color(0.42, 0.22, 0.62).lerp(Color(0.85, 0.7, 1.0), clampf(1.0 - r / 4.0, 0.0, 1.0))
			col.a = cov
			img.set_pixel(x, y, col)
	_tex = ImageTexture.create_from_image(img)
	return _tex

func _prof_draw() -> void:
	if sim == null or sim.blood == null:
		return
	var tex := _virion()
	var half := Vector2(12, 12)
	if bool(Game.settings.get("reduced_motion", false)):
		for p in sim.blood.pathogens:
			var pos: Vector2 = sim.blood.position_of(p)
			draw_texture(tex, pos - half)
		return
	# each virion tumbles and throbs on its own phase, so a vessel full of them looks alive
	var now: float = Time.get_ticks_msec() / 1000.0
	for p in sim.blood.pathogens:
		var pos: Vector2 = sim.blood.position_of(p)
		var h: float = float(p.get("ph", -1.0))
		if h < 0.0:
			h = randf()
			p["ph"] = h   # view-only phase, kept on the pathogen record
		var dir: float = 1.0 if h < 0.5 else -1.0
		draw_set_transform(pos, dir * now * 1.6 + h * TAU, Vector2.ONE * (0.9 + 0.12 * sin(now * 5.0 + h * 20.0)))
		draw_texture(tex, -half)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
