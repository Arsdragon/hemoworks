extends RefCounted
## Sixteen true poses from the Blender rig. Share the texture and all its
## region views across every instance of the same species in one battle.
const PATH := "res://assets/sculpt/motion/%s.png"
const PERIOD := {
	"heart": 18, "lung": 84, "gut": 60, "liver": 72, "mast_cell": 54,
	"antibody_gland": 60, "lymph_node": 72, "nerve_node": 36,
	"stem_cell": 84, "pump": 18, "macrophage": 66, "complement": 48,
	"spleen": 72, "nk_cell": 48, "phage": 36, "driller": 48, "tumor": 84,
	"spore_mite": 12, "spore_sac": 72, "spore_mother": 60, "mite_armor": 30,
	"mite_fast": 18, "mite_split": 30, "mite_regen": 30
}
var id: String
var frames: Array[AtlasTexture] = []
var rate: float


func _init(key: String) -> void:
	id = key
	var file := PATH % key
	if not PERIOD.has(id) or not ResourceLoader.exists(file):
		return
	var sheet := load(file) as Texture2D
	if sheet == null or sheet.get_width() != sheet.get_height() or sheet.get_width() % 4:
		return
	rate = 24.0 / float(PERIOD[id])
	var side := sheet.get_width() / 4.0
	for i in 16:
		var frame := AtlasTexture.new()
		frame.atlas = sheet
		frame.region = Rect2(side*(i%4),side*floori(i/4.0),side,side)
		frame.filter_clip = true
		frames.append(frame)


func pose(cycle: float) -> Texture2D:
	return frames[posmod(roundi(cycle*16.0),16)]


func organ(t: float, beats: float) -> Texture2D:
	# Two contractions in the native heart and pump clip. Each baked strip
	# contains one of them so it follows 50–140 bpm, including speed changes.
	if id == "heart":
		return pose(beats)
	if id == "pump":
		return pose(beats+0.12)
	return pose(t*rate)


func infection(t: float, distance: float, phase: float) -> Texture2D:
	var start := phase/TAU
	if id == "spore_mite" or id.begins_with("mite_"):
		return pose(start+distance/22.0)
	if id == "spore_mother":
		return pose(start+distance/62.0+t*.13)
	return pose(start+t*rate)
