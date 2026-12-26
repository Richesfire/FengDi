extends RefCounted
## 每个短音的数据依次是变体数和基础增益（dB）。脚步与挥空给命中声留出余量。
const MOTION := {
	"step_soil":[8,-8.0], "step_grass":[8,-9.0], "step_stone":[8,-7.5], "step_water":[8,-11.0],
	"run_soil":[8,-8.0], "run_grass":[8,-9.0], "run_stone":[8,-7.5],
	"hoof_soil":[8,-7.0], "hoof_grass":[8,-8.0], "hoof_stone":[8,-9.0], "hoof_water":[8,-10.5],
	"trot_soil":[8,-6.5], "trot_stone":[8,-8.5], "gear":[4,-15.0], "land":[4,-7.0],
	"tack":[4,-11.0], "coin":[4,-10.0], "page":[1,-12.0], "ui_tick":[1,-17.0],
	"ui_accept":[1,-12.0], "ui_back":[1,-13.0]
}
const COMBAT := {
	"swing":[3,-10.0], "heavy":[3,-9.0], "thrust":[3,-10.0], "impact":[3,-5.5],
	"armor":[3,-6.0], "parry":[3,-8.0], "shield":[3,-6.0], "bow":[3,-7.5],
	"arrow":[3,-9.0], "wood":[3,-8.0], "draw":[3,-9.0], "sheathe":[3,-10.0], "fist":[3,-6.0]
}
const NATURE := ["wind", "forest", "night", "river", "town"]
var streams := {}
var _recent := {}
var rng := RandomNumberGenerator.new()


func prepare() -> void:
	rng.randomize()
	for folder: String in ["motion","combat"]:
		var group := MOTION if folder == "motion" else COMBAT
		for key: String in group:
			var count: int = group[key][0]
			var variants: Array[AudioStreamOggVorbis] = []
			for i in count:
				var id := key if count == 1 else "%s_%d" % [key,i+1]
				var clip := read(folder, id)
				if clip:
					variants.append(clip)
			streams[key] = variants


static func read(folder: String, id: String) -> AudioStreamOggVorbis:
	var path := "res://assets/sfx/%s/%s.ogg" % [folder,id]
	var clip: AudioStreamOggVorbis
	if FileAccess.file_exists(path + ".import") and ResourceLoader.exists(path):
		clip = ResourceLoader.load(path, "AudioStreamOggVorbis") as AudioStreamOggVorbis
	elif FileAccess.file_exists(path):
		clip = AudioStreamOggVorbis.load_from_file(path)
	if clip == null:
		push_warning("找不到音效 " + path)
	else:
		clip.loop = folder == "nature"
	return clip


func pick(key: String) -> AudioStreamOggVorbis:
	if not streams.has(key) or streams[key].is_empty():
		return null
	var count: int = streams[key].size()
	if count == 1:
		return streams[key][0]
	# 长途移动时排除最近四次落脚，避免左右两声交替成固定节拍。
	var recent: Array = _recent.get(key, [])
	var remaining := rng.randi_range(0, count - recent.size() - 1)
	var index := 0
	for candidate in count:
		if candidate in recent:
			continue
		if remaining == 0:
			index = candidate
			break
		remaining -= 1
	recent.append(index)
	if recent.size() > (4 if count >= 8 else 1):
		recent.pop_front()
	_recent[key] = recent
	return streams[key][index]


static func contact(key: String) -> bool:
	return key.begins_with("step_") or key.begins_with("run_") \
			or key.begins_with("hoof_") or key.begins_with("trot_")


static func level(key: String) -> float:
	return float(MOTION[key][1] if MOTION.has(key) else COMBAT[key][1])
