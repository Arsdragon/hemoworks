extends RefCounted
## Install the Blender top views into the 2D layer. No SubViewport, model or
## animation player is needed during a fight. Walls and blood stay procedural.
const Cycle := preload("res://scripts/ui/model_cycle.gd")
var _cycles: Dictionary = {}
var _counts: Dictionary = {}
var _reduced: bool
var _layer: OrganLayer
var _original_filter: CanvasItem.TextureFilter
var _classic: bool

func attach(layer: OrganLayer) -> void:
	_layer = layer
	_original_filter = layer.texture_filter
	_apply()
	layer.sim.organ_added.connect(_added)
	layer.sim.organ_removed.connect(_removed)
	Game.settings_changed.connect(_refresh)

func _refresh() -> void:
	if is_instance_valid(_layer) and (_classic != ArkArt.classic() or _reduced != UIMotion.reduced()):
		_apply()

func _apply() -> void:
	_classic = ArkArt.classic()
	_reduced = UIMotion.reduced()
	_layer.texture_filter = _original_filter if _classic else CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_cycles.clear()
	_counts.clear()
	# Rim workers hold their own previous source image. Finish pending jobs
	# before replacing the cached silhouettes, outlet samples and outlines.
	for task: Array in _layer._rim_tasks.values():
		WorkerThreadPool.wait_for_task_completion(int(task[0]))
	_layer._rim_tasks.clear()
	_layer._img.clear()
	_layer._sprouts_dirty = true
	for id: String in Defs.organs:
		if id == "membrane":
			continue
		OrganLayer._rims.erase(id)
		OrganLayer._sil.erase("organ:" + id)
		_layer._tex.erase(id)
		if not _classic:
			var texture := ArkArt.sculpt(id)
			if texture != null:
				_layer._tex[id] = texture
	for o in _layer.sim.organs:
		if not o.has_role("wall"):
			OrganLayer.silhouette("organ:" + o.def_id, _layer.texture_for(o.def_id))
			_added(o)
	_layer.queue_redraw()

func _added(o) -> void:
	if _reduced or _classic or o.has_role("wall"):
		return
	var key: String = o.def_id
	_counts[key] = int(_counts.get(key,0))+1
	if _counts[key] == 1:
		var strip := Cycle.new(key)
		if not strip.frames.is_empty():
			_cycles[key] = strip

func _removed(o, _destroyed: bool) -> void:
	var key: String = o.def_id
	if not _counts.has(key):
		return
	_counts[key] -= 1
	if _counts[key] == 0:
		_cycles.erase(key)
		_counts.erase(key)
		_layer._tex[key] = ArkArt.sculpt(key)

func advance() -> void:
	if _cycles.is_empty() or not is_instance_valid(_layer):
		return
	var t: float = _layer.sim.time
	var beats: float = _layer.sim.beat_clock
	for key: String in _cycles:
		var strip: Cycle = _cycles[key]
		_layer._tex[key] = strip.organ(t,beats)
