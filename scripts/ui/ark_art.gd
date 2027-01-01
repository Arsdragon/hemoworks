class_name ArkArt
extends RefCounted
## Shared art direction. Load only the cutouts requested by the current screen.
## Large environment plates belong to their page, never to the permanent cache.

const INK := Color("#091329")
const AQUA := Color("#4ff5ea")
const CORAL := Color("#ff718d")
const BRIGHT := Color("#fff5f9")
const SANS := preload("res://assets/fonts/Onest.ttf")
const WARDS := "res://assets/branding/wards/%s.png"
const ART := "res://assets/art/"
const SCULPT := "res://assets/sculpt/%s.png"
const ICONS := "res://assets/sprites/atlas/%s.png"
const ORGANS := "res://assets/sprites/organs/%s.png"
const ENEMIES := "res://assets/sprites/enemies/%s.png"
const MUTATIONS := {
	"elastic_vessels": "vessel", "athlete_heart": "heart", "long_reach": "artery",
	"fever_control": "fever", "white_blood": "antibody", "killer_cells": "nk_cell",
	"symbiotic_flora": "gut", "iron_liver": "liver", "frugal_metabolism": "glucose",
	"regenerative_tissue": "stem_cell", "cartilage_armor": "membrane", "deep_breath": "lung",
}
static var _weights: Dictionary = {}
static var _icons: Dictionary = {}


static func font(weight: int = 500) -> Font:
	if not _weights.has(weight):
		var f := FontVariation.new()
		f.base_font = SANS
		f.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
		_weights[weight] = f
	return _weights[weight]


static func theme() -> Theme:
	var ui := UITheme.get_theme()
	if ui.default_font != font(500):
		ui.default_font = font(500)
		ui.set_font("font", "Button", font(600))
		ui.set_font("font", "CheckButton", font(550))
		ui.set_font("font", "OptionButton", font(600))
	return ui


static func sculpt(id: String) -> Texture2D:
	var path := SCULPT % id
	if not _icons.has(path) and ResourceLoader.exists(path):
		_icons[path] = load(path) as Texture2D
	return _icons.get(path)


static func field_icon(id: String) -> Texture2D:
	if not classic() and (Defs.organs.has(id) or Defs.enemies.has(id) or
			id in ["valve", "valve_shut", "artery", "vessel"] or id.begins_with("mite_")):
		var texture := sculpt(id)
		if texture != null:
			return texture
	return icon(id)


static func classic() -> bool:
	return bool(Game.settings.get("classic_sprites", false))


static func icon(id: String) -> Texture2D:
	if id == "":
		return null
	if not _icons.has(id):
		for pattern: String in [ICONS, ORGANS, ENEMIES]:
			var path := pattern % id
			if ResourceLoader.exists(path):
				_icons[id] = load(path)
				break
	return _icons.get(id)


## Specimen medals share three small texture sheets. The regions are square and
## padded so the full silhouette stays visible even while a reward pops in.
const MEDALS := {
	"FIRST_PULSE": [1, 39, 19, 203], "TUTORIAL": [1, 264, 1, 232], "ARTERY": [1, 519, 20, 204],
	"QUARANTINE": [1, 19, 237, 224], "WAVE10": [1, 257, 227, 234], "MOTHER": [1, 505, 224, 244],
	"CAMPAIGN": [2, 32, 4, 223], "HARD": [2, 277, 12, 212], "NO_LOSS": [2, 509, 10, 233],
	"EVOLVED": [2, 13, 219, 257], "CHRONIC30": [2, 253, 222, 249], "CLEAN_BLOOD": [2, 507, 240, 232],
	"FIRST_DNA": [3, 23, 25, 214], "NEW_CELL": [3, 267, 9, 229], "MATURITY": [3, 520, 20, 220],
	"GENOME_10": [3, 11, 248, 243], "ARK_SAVED": [3, 254, 249, 244], "ALL_STARS": [3, 510, 248, 242],
}


static func draw_medal(ci: CanvasItem, id: String, pos: Vector2, radius: float,
		fallback: String, alpha: float = 1.0, earned: bool = true) -> void:
	if radius <= 0.0 or alpha <= 0.0:
		return
	var info: Array = MEDALS.get(id, [])
	var sheet: Texture2D = icon("medals_%d" % info[0]) if info else null
	if sheet == null:
		if earned:
			StarArt.draw_ach_medal(ci, pos, radius, fallback, alpha, true)
		else:
			StarArt.draw_ach_locked(ci, pos, radius, fallback, alpha)
		return
	var area := Rect2(info[1], info[2], info[3], info[3])
	var half := Vector2.ONE * radius
	var tint := Color(1.0, 1.0, 1.0, alpha) if earned else Color(0.74, 0.81, 0.96, alpha * 0.83)
	if earned:
		ci.draw_circle(pos, radius * 0.94, Color(1.0, 0.65, 0.14, 0.08 * alpha), true, -1.0, true)
	ci.draw_texture_rect_region(sheet, Rect2(pos - half, half * 2.0), area, tint)
	if not earned:
		var anchor := pos + half * 0.63
		var lock_color := Color("#badbf3")
		ci.draw_circle(anchor, radius * 0.29, INK, true, -1.0, true)
		ci.draw_circle(anchor, radius * 0.29, Color("#587699"), false, 1.5, true)
		ci.draw_arc(anchor - Vector2(0, 0.026) * radius, radius * 0.087, PI, TAU, 12, lock_color, radius * 0.048, true)
		ci.draw_rect(Rect2(anchor - radius * Vector2(0.132, 0.03), radius * Vector2(0.264, 0.17)), lock_color)


static func picture(tex: Texture2D, extent: Vector2, cover: bool = false) -> TextureRect:
	var pic := TextureRect.new()
	pic.texture = tex
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED if cover else TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR if cover else CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	pic.custom_minimum_size = extent
	return pic


static func glyph(id: String, side: int) -> TextureRect:
	var pic := picture(icon(id), Vector2(side, side))
	pic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	pic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return pic


## A consistent, high-contrast action button for entering a mission or accepting a choice.
static func primary(b: Button, point_size: int = 22) -> void:
	b.add_theme_font_override("font", font(750))
	b.add_theme_font_size_override("font_size", point_size)
	b.add_theme_color_override("font_color", BRIGHT)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_disabled_color", UITheme.TEXT_DIM)
	b.add_theme_stylebox_override("normal", UITheme.key_box(Color("#a33257"), Color("#ff90a3"), 2, 9, 0.70, 11.0))
	b.add_theme_stylebox_override("hover", UITheme.key_box(Color("#d04362"), Color("#ffd6d7"), 2, 9, 1.0, 11.0))
	b.add_theme_stylebox_override("pressed", UITheme.key_box(Color("#802044"), Color("#fd919b"), 2, 9, 0.4, 11.0))
	b.add_theme_stylebox_override("focus", UITheme.key_box(Color.TRANSPARENT, AQUA, 2, 9, 0.5, 11.0))
	b.add_theme_stylebox_override("disabled", UITheme.key_box(Color("#17273e"), Color("#34516a"), 1, 9, 0.0, 11.0))
	UITheme.animate_key(b, 0.85, true)


## A specimen on a backlit plate. Texture and ornament move independently of state,
## so there is never a stale screenshot of a gene or a pasted cost.
class Specimen extends Control:
	var image: Texture2D
	var ink := UITheme.ACCENT
	var _clock := 0.0
	var _tick := 0.0

	func _init(tex: Texture2D, color: Color, height: float = 210.0) -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		custom_minimum_size = Vector2(0, height)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		image = tex
		ink = color

	func _process(delta: float) -> void:
		if UIMotion.reduced() or not is_visible_in_tree():
			return
		_clock += delta
		_tick += delta
		if _tick >= 1.0 / 30.0:
			_tick = 0.0
			queue_redraw()

	func _draw() -> void:
		if image == null or minf(size.x, size.y) <= 2.0:
			return
		var ctr := size * 0.5
		var side := minf(size.x, size.y) * 0.94
		for i in 12:
			draw_circle(ctr, side * (0.54 - i * 0.028), Color(ink, 0.023 + 0.002 * i), true, -1.0, true)
		for k in 4:
			var angle := k * PI * 0.5 + _clock * 0.095
			draw_arc(ctr, side * 0.506, angle + 0.12, angle + 1.42, 28, Color(ink, 0.24), 1.2, true)
			var pt := ctr + Vector2.from_angle(angle) * side * 0.506
			draw_circle(pt, 5.0, Color(ink, 0.12), true, -1, true)
			draw_circle(pt, 2.2, ink, true, -1, true)
		var extent := Vector2.ONE * side
		var pos := ctr - extent * 0.5
		draw_texture_rect(image, Rect2(pos + Vector2(0, 5), extent), false, Color(0.02, 0.01, 0.09, 0.44))
		draw_texture_rect(image, Rect2(pos, extent), false)
