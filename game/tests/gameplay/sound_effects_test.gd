extends SceneTree
## 不触碰存档。检查资源、事件分流、暂停时界面操作和音频线程的实际输出。
const Settings := preload("res://scripts/ui/menus/settings_menu.gd")
const Director := preload("res://scripts/audio/sound_director.gd")
const Bank := preload("res://scripts/audio/sound_bank.gd")
const Scape := preload("res://scripts/audio/soundscape.gd")
const Steps := preload("res://scripts/audio/footsteps.gd")
const Events := preload("res://action/scripts/sound_events.gd")
const Terrain := preload("res://scripts/terrain/terrain_gen.gd")

class Options extends Settings:
	func load_cfg() -> void: pass
	func save_cfg() -> void: pass

class Stage extends Node:
	enum St { MENU, GAME }
	var state := St.MENU
	var settings_menu := Options.new()
	var boot_layer: Node
	var menu_box: Control
	var player: CharacterBody3D
	var _traveling := false
	var _soul := false

var stage := Stage.new()
var sound := Director.new()
var count := 0
var failures := 0
var played: Array[String] = []


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	count += 1
	if not ok:
		failures += 1
		print("[音效] FAIL ",label)


func attach(bus: int) -> AudioEffectCapture:
	var cap := AudioEffectCapture.new()
	cap.buffer_length = 0.7
	AudioServer.add_bus_effect(bus,cap)
	return cap


func peak(cap: AudioEffectCapture) -> float:
	var frames := cap.get_frames_available()
	if frames == 0:
		return 0.0
	var level := 0.0
	for pair in cap.get_buffer(frames):
		level = maxf(level,maxf(absf(pair.x),absf(pair.y)))
	return level


func check_bank() -> void:
	var total := 0
	for group: Dictionary in [Bank.COMBAT,Bank.MOTION]:
		for key: String in group:
			var variants: Array = sound.bank.streams[key]
			total += variants.size()
			var good: bool = variants.size() == group[key][0]
			for clip: AudioStreamOggVorbis in variants:
				good = good and not clip.loop and clip.get_length() > 0.025
			check(good,"短音解码 " + key)
			if variants.size() > 1:
				var recent := []
				var limit := 4 if Bank.contact(key) else 1
				for i in 40:
					var next := sound.bank.pick(key)
					good = good and next != null and not next in recent
					recent.append(next)
					if recent.size() > limit:
						recent.pop_front()
				check(good, "避开最近 %d 次 " % limit + key)
	for key: String in Bank.NATURE:
		var voice: AudioStreamPlayer = sound.ambience.layers[key]
		check(voice.bus == &"Ambience" and voice.stream != null and voice.stream.loop \
				and voice.stream.get_length() > 32.0,"环境循环 " + key)
	check(total == 163 and sound.ambience.layers.size() == 5,"163 个短音、5 层环境")


func check_contact() -> void:
	check(Steps.crossed(.10, .12, Steps.WALK) == 0, "左脚落地")
	check(Steps.crossed(.12, .14, Steps.WALK) == -1, "同一落脚不连响")
	check(Steps.crossed(-1.0, .7, Steps.RUN) == -1, "恢复移动不追补前半步")
	check(Steps.crossed(.65, .70, Steps.RUN) == 1, "跑步右脚落地")
	check(Steps.crossed(.97, .01, Steps.HORSE.walk[0]) == 0, "跨循环的首蹄")
	check(Steps.crossed(.40, .40, Steps.HORSE.gallop[0]) == -1, "动画停下不重复")
	for key: String in Steps.HORSE:
		var beats: Array = Steps.HORSE[key][0]
		var notes := []
		for i in 100:
			var k := Steps.crossed(i*.01, ((i+1)%100)*.01, beats)
			if k >= 0:
				notes.append(k)
		notes.sort()
		check(notes == range(beats.size()),"每蹄每圈只触发一次 " + key)
	check(Steps.HORSE.walk_back[0].size() == 2, "倒退是两组对角蹄")
	check(Steps.hoof_cue("trot",0,"stone") == "trot_stone" and \
			Steps.hoof_cue("canter",1,"soil") == "trot_soil", "对角双蹄使用同拍录音")
	check(Steps.hoof_cue("gallop",1,"grass") == "hoof_grass" and \
			Steps.hoof_cue("walk",0,"water") == "hoof_water", "草地和浅水各自选声")


func check_ground() -> void:
	var plain := Terrain.LF_PLAIN
	var forest := Terrain.LF_FOREST
	var dry := Vector3(1e12,0,-999)
	var wet := Vector3(0,16,85)
	check(Scape.surface(plain,dry,0,false) == "soil","土路")
	check(Scape.surface(forest,dry,0,false) == "grass","草地")
	check(Scape.surface(forest,wet,85.0,false) == "water","浅水")
	check(Scape.surface(plain,wet,93,false) == "soil","人在水面以上")
	check(Scape.surface(plain,wet,85,true) == "stone","城街")
	var day := Scape.landscape(750,false,forest,wet,85)
	var night := Scape.landscape(1380,false,forest,wet,85)
	var town := Scape.landscape(750,true,plain,dry,0)
	check(day.forest > 0.3 and day.river > 0.3 and day.night == 0.0,"林间河岸混音")
	check(night.forest == 0.0 and night.night > 0.3,"入夜鸟鸣换夜虫")
	check(town.town > 0.3 and not town.has("river"),"街市无凭空水声")


func run() -> void:
	root.add_child(stage)
	var settings := stage.settings_menu
	stage.add_child(settings)
	settings.setup(null)
	var fx := AudioServer.get_bus_index("Effects")
	var amb := AudioServer.get_bus_index("Ambience")
	var music := AudioServer.get_bus_index("Music")
	check(fx > 0 and amb > 0 and fx != amb and music != fx,"独立总线")
	var effects := attach(fx)
	var nature := attach(amb)
	stage.add_child(sound)
	sound.played.connect(func(key: String, _spatial: bool): played.append(key))
	check_bank()
	check_contact()
	check_ground()
	await create_timer(0.65).timeout
	paused = true
	var button := Button.new()
	button.text = "返回"
	stage.add_child(button)
	effects.clear_buffer()
	nature.clear_buffer()
	button.pressed.emit()
	await create_timer(0.30).timeout
	var ui_peak := peak(effects)
	var wind_peak := peak(nature)
	print("[音效] 界面峰值 ",ui_peak," 环境峰值 ",wind_peak)
	check(ui_peak > 0.001 and "ui_back" in played,"暂停后新增按钮有声音")
	check(wind_peak > 0.0001,"风声进入环境总线")
	settings.open()
	settings._choose_tab(2,true)
	settings._rows[2]._set_value(0.0,true)
	check(AudioServer.is_bus_mute(fx) and not AudioServer.is_bus_mute(amb) and not AudioServer.is_bus_mute(music),"只关音效")
	settings._rows[2]._set_value(0.85,true)
	settings._rows[3]._set_value(0.0,true)
	check(not AudioServer.is_bus_mute(fx) and AudioServer.is_bus_mute(amb) and not AudioServer.is_bus_mute(music),"只关环境")
	settings._reset_defaults()
	check(not AudioServer.is_bus_mute(amb) and is_equal_approx(settings.ambience_volume,.7),"恢复默认")
	settings.close()
	paused = false
	await create_timer(.4).timeout
	var cam := Camera3D.new()
	stage.add_child(cam)
	cam.current = true
	stage.player = CharacterBody3D.new()
	stage.add_child(stage.player)
	var other := CharacterBody3D.new()
	stage.add_child(other)
	sound.set_process(false)
	sound.set_physics_process(false)
	stage.state = stage.St.GAME
	effects.clear_buffer()
	Events.swing(stage.player,"side","left")
	await create_timer(.24).timeout
	var swing_peak := peak(effects)
	check(swing_peak > .005 and "swing" in played,"主角挥砍实声")
	Events.swing(stage.player,"pole","up")
	Events.swing(stage.player,"lance","thrust")
	Events.hit(stage.player,null,"kick",false)
	Events.hit(stage.player,null,"projectile",true)
	check("heavy" in played and "thrust" in played and "armor" in played and "fist" in played,"事件按动作与受击类型分流")
	other.position = Vector3(0,0,-60)
	var n := played.size()
	Events.at(other,"shield")
	check(played.size() == n,"不播远处格挡")
	other.position = Vector3(1,0,-3)
	await create_timer(.75).timeout
	effects.clear_buffer()
	Events.at(other,"shield")
	await create_timer(.28).timeout
	var hit_peak := peak(effects)
	print("[音效] 挥砍峰值 ",swing_peak," 附近盾挡峰值 ",hit_peak)
	check(played.back() == "shield" and hit_peak > .001,"附近盾挡实际进入总线")
	check(not Events.pass_by(other,other,Vector3(12,1,0),Vector3(8,1,0)),"远箭暂不响")
	check(Events.pass_by(other,other,Vector3(-4,1,1),Vector3(4,1,1)) and played.back() == "arrow","掠过耳边")
	for i in 90:
		Events.at(other,"impact")
	check(sound._nearby.size() == 12 and played.count("impact") == 1,"密集战斗限流")
	# 模拟读档按钮先换场景，再轮到旧界面的音效回调。
	var reload_button := Button.new()
	reload_button.pressed.connect(stage.remove_child.bind(sound))
	stage.add_child(reload_button)
	var previous := played.size()
	reload_button.pressed.emit()
	check(not sound.is_inside_tree() and played.size() == previous,"切场后旧按钮不再发声")
	sound.free()
	AudioServer.remove_bus_effect(fx,0)
	AudioServer.remove_bus_effect(amb,0)
	stage.queue_free()
	await create_timer(.3).timeout
	print("[音效] 核对 %d 项，失败 %d" % [count,failures])
	print("[音效] ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
