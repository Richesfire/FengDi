extends RefCounted
## 环境声独立于配乐。探测河岸使用与水面渲染相同的半宽和水位。
const Bank := preload("res://scripts/audio/sound_bank.gd")
const Terrain := preload("res://scripts/terrain/terrain_gen.gd")
const Rivers := preload("res://scripts/terrain/river_surface.gd")
const WorldSky := preload("res://scripts/world/world_sky.gd")
var layers := {}
var targets := {}
var ground := "soil"
var _last := Vector2.INF
var _kind := Terrain.LF_PLAIN
var _water := Vector3(1e12, 0.0, -999.0)
var _clock := 0.0


func build(parent: Node) -> void:
	for key: String in Bank.NATURE:
		var voice := AudioStreamPlayer.new()
		voice.name = key.to_pascal_case()
		voice.bus = &"Ambience"
		voice.stream = Bank.read("nature", key)
		voice.volume_db = -80.0
		parent.add_child(voice)
		layers[key] = voice


static func surface(kind: int, water: Vector3, height: float, street: bool) -> String:
	if street:
		return "stone"
	if WorldSky.below_surface(water, height - 0.08):
		return "water"
	if kind in [Terrain.LF_FOREST, Terrain.LF_TAIGA, Terrain.LF_STEPPE, Terrain.LF_WETLAND]:
		return "grass"
	return "soil"


static func landscape(minute: float, town: bool, kind: int, water: Vector3, height: float) -> Dictionary:
	var hour := fposmod(minute, 1440.0) / 60.0
	var light := smoothstep(4.8, 6.7, hour) * (1.0 - smoothstep(17.9, 20.0, hour))
	var forest := kind in [Terrain.LF_FOREST, Terrain.LF_TAIGA]
	var gain := {"wind":0.13 if town else (0.21 if forest else 0.34)}
	if town:
		gain["town"] = lerpf(0.13,0.48,light)
	elif forest:
		gain["forest"] = 0.46 * light
	if kind not in [Terrain.LF_GLACIAL, Terrain.LF_ICE, Terrain.LF_DESERT]:
		gain["night"] = (0.25 if town else 0.42) * (1.0 - light)
	if water.y > 0.0 and water.z > -900.0:
		var bank := maxf(0.0,water.x - Rivers.render_half(water.y))
		var distance := Vector2(bank,height-water.z).length()
		gain["river"] = 0.55 * (1.0-smoothstep(5.0,78.0,distance))
	return gain


func sample(world: Node, hero: Node3D) -> void:
	ground = "soil"
	if world.boot_layer != null or world._traveling:
		targets = {}
		_last = Vector2.INF
		return
	if world.state == world.St.MENU:
		targets = {"wind":0.21}
		if is_instance_valid(hero):
			targets["wind"] = 0.32
		elif is_instance_valid(world.menu_box) and is_instance_valid(world.menu_box._land):
			var scene: int = world.menu_box._land.scene_index
			if scene in [1,2]:
				targets["town"] = 0.21
			elif scene in [4,5]:
				targets["river"] = 0.18
		return
	if not is_instance_valid(hero) or not is_instance_valid(world.terrain):
		targets = {}
		return
	var ll: Vector2 = world._player_lonlat()
	if ll.distance_squared_to(_last) > 0.000045 * 0.000045:
		_last = ll
		_kind = Terrain.landform_kind(ll.x, ll.y, 0.0)
		_water = Rivers.profile(ll.x, ll.y)
	var height: float = hero.global_position.y - world.terrain.global_position.y
	if hero.riding and is_instance_valid(hero.mount_horse):
		height = hero.mount_horse.global_position.y - world.terrain.global_position.y
	var street: bool = is_instance_valid(world.recruit_street) and world.recruit_street.inside()
	ground = surface(_kind, _water, height, street)
	targets = landscape(world.clock_min, street, _kind, _water, height)


func advance(world: Node, hero: Node3D, delta: float) -> void:
	_clock -= delta
	if _clock <= 0.0:
		_clock = 0.22
		sample(world, hero)
	var dim := 0.42 if world.get_tree().paused and not world.settings_menu.visible else 1.0
	if world.settings_menu.music_preview != "":
		dim = 0.2
	for key: String in layers:
		var voice: AudioStreamPlayer = layers[key]
		if not voice.stream:
			continue
		var target := float(targets.get(key, 0.0)) * dim
		if not voice.playing:
			if target < 0.001:
				continue
			voice.play(fposmod(Time.get_ticks_msec() * 0.001, voice.stream.get_length()))
		var next := move_toward(voice.volume_linear, target, delta * (0.40 if target > 0 else 0.28))
		if next <= 0.0001 and target <= 0.0:
			voice.stop()
			voice.volume_db = -80.0
		else:
			voice.volume_linear = next
