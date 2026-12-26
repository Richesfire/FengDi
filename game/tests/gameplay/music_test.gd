extends SceneTree
## 只在内存设置和独立舞台运行，不读写用户存档。直接检查解码后的 Music 总线。
const Catalog := preload("res://scripts/audio/music_catalog.gd")
const Context := preload("res://scripts/audio/music_context.gd")
const Director := preload("res://scripts/audio/music_director.gd")
const Settings := preload("res://scripts/ui/menus/settings_menu.gd")
const Terrain := preload("res://scripts/terrain/terrain_gen.gd")
class Options extends Settings:
	func load_cfg() -> void: pass
	func save_cfg() -> void: pass

class Stage extends Node:
	enum St { MENU, GAME }
	var state := St.MENU
	var settings_menu := Options.new()
	var boot_layer: Node
	var _traveling := false
	var wilds: Node

var count := 0
var failures := 0
var world := Stage.new()
var score := Director.new()
var mix := score.mixer


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> bool:
	count += 1
	if not ok:
		failures += 1
		print("[配乐] FAIL ", label)
	return ok


func wait_for(id: String) -> bool:
	var until := Time.get_ticks_msec() + 4000
	while Time.get_ticks_msec() < until:
		await process_frame
		if mix.current == id and mix.wanted == id and mix._pending == null and mix._loading == "":
			return check(true, id)
	return check(false, "等待 " + id + " 实际 " + mix.current + " → " + mix.wanted)


func catalog_checks() -> void:
	var dry := Vector3(1e12, 0, -999)
	check(Context.landscape(Terrain.LF_FOREST,dry) == "forest", "林地")
	check(Context.landscape(Terrain.LF_MTN_KARST,dry) == "mountain", "山地")
	check(Context.landscape(Terrain.LF_PLAIN,Vector3(90,20,100)) == "river", "河岸")
	check(Context.landscape(Terrain.LF_PLAIN,dry) == "plain", "旷野")
	check(Context.place(1440+375,false,false,"plain") == "morning", "次日黎明")
	check(Context.place(1080,false,false,"plain") == "dusk", "入暮")
	check(Context.place(1440+120,true,false,"plain") == "town_night", "城内夜色")
	check(Context.place(540,false,true,"river") == "march", "带兵行进")
	check(Context.place(0,false,true,"river") == "night", "夜间行军")
	check(Context.place(720,true,false,"plain") == "town", "白天城镇")
	var rng := RandomNumberGenerator.new()
	rng.seed = 216
	check(Catalog.gap_seconds(0,rng)==0.0 and Catalog.gap_seconds(1,rng)<80.0 and Catalog.gap_seconds(2,rng)>90.0, "连续和两档留白")
	for key: String in Catalog.POOLS:
		var previous: Array[String] = []
		var good := true
		for i in 40:
			var id := Catalog.choose(key,previous,{},rng,i==0)
			good = good and id not in previous and Catalog.TRACKS.has(id)
			previous.append(id)
			if previous.size() > 2:
				previous.pop_front()
		check(good,"避免连播 " + key)
	check(Catalog.choose("river",[],{"river":true},rng,true) in ["forest","morning","road"],"河岸曲缺失可换曲")
	for id: String in Catalog.TRACKS:
		var stream := load(Catalog.path(id)) as AudioStreamOggVorbis
		check(stream != null and stream.get_length() > (10.0 if id in Director.CODA else 90.0), "解码 " + id)


func run() -> void:
	catalog_checks()
	root.size = Vector2i(1280,720)
	root.add_child(world)
	var settings := world.settings_menu
	world.add_child(settings)
	settings.setup(null)
	var bus := AudioServer.get_bus_index("Music")
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 0.35
	AudioServer.add_bus_effect(bus, capture)
	world.add_child(score)
	if await wait_for("title"):
		var deck := mix.decks[mix._front]
		check(deck.bus == &"Music" and deck.stream.loop, "首页走 Music 总线并循环")
		paused = true
		await create_timer(0.4).timeout
		capture.clear_buffer()
		await create_timer(0.2).timeout
		var buffer := capture.get_buffer(capture.get_frames_available())
		var peak := 0.0
		for frame in buffer:
			peak = maxf(peak, frame.length())
		print("[配乐] Music 总线 ", buffer.size(), " 帧，峰值 ", peak)
		check(peak > 0.00001 and mix.position() > 0.05, "暂停时仍有实际音频")
		deck.seek(deck.stream.get_length() - 0.18)
		await create_timer(0.5).timeout
		check(deck.playing and mix.current == "title" and mix.position() < 1.5, "标题首尾循环")
		deck.seek(40.0)
		await create_timer(0.13).timeout
		settings.open()
		settings._choose_tab(2,true)
		var row := settings._rows[-1]
		row._set_value("forest",true)
		await wait_for("forest")
		for id in ["march","night","river","dusk","title"]:
			row._set_value(id,true)
			await process_frame
		await wait_for("title")
		check(mix.position() < 3.0 and settings._now_playing.text.contains("万里河山"), "快速试听只兑现最后一首")
		settings._choose_tab(0,true)
		await wait_for("title")
		check(settings.music_preview == "" and mix.position() >= 39.0, "退出试听还原原曲位置")
		settings._choose_tab(2,true)
		settings._rows[1]._set_value(0.0,true)
		check(AudioServer.is_bus_mute(bus) and not AudioServer.is_bus_mute(0), "音乐独立静音")
		settings._rows[1]._set_value(0.8,true)
		settings._rows[-2]._set_value(0,true)
		settings._rows[-1]._set_value("victory",true)
		await wait_for("victory")
		mix.decks[mix._front].seek(mix.decks[mix._front].stream.get_length()-0.15)
		await wait_for("title")
		check(settings.music_preview=="" and mix.position()>=39.0, "试听自然结束时恢复原来的音乐")
		settings.close()
		paused = false
		await create_timer(0.25).timeout
		check(score._spacing == 0 and not AudioServer.is_bus_mute(bus), "实时更新曲间隔与音量")
	score.set_process(false)
	score.advance("plain","",0.3)
	await wait_for("plain")
	score.advance("forest","",12.0)
	check(mix.wanted == "plain", "连续过境不截断旧曲")
	if mix._front >= 0:
		var deck := mix.decks[mix._front]
		deck.seek(deck.stream.get_length()-3.0)
		await create_timer(0.15).timeout
		score.advance("river","",0.2)
		await wait_for("river")
	score.advance("alert","",0.22)
	check(score.mode != "alert", "短暂追击不抖动")
	score.advance("alert","",0.5)
	await wait_for("alert")
	score.advance("skirmish","",0.2)
	await wait_for("skirmish")
	score.advance("host","",0.2)
	await wait_for("host")
	score.advance("plain","victory",0.2)
	await wait_for("victory")
	score.advance("town","",2.0)
	check(score.mode == "victory", "短笺仍在时胜利乐句只发一次")
	score.advance("skirmish","",0.2)
	await wait_for("skirmish")
	score.advance("down","defeat",0.2)
	await wait_for("loss")
	if mix._front >= 0:
		mix.decks[mix._front].seek(mix.decks[mix._front].stream.get_length()-0.25)
		await wait_for("")
		score.advance("down","",0.2)
		await wait_for("lament")
	score.advance("town","",0.2)
	check(mix.wanted in Catalog.POOLS.town and mix.wanted != "river", "回城选曲避开最近播放")
	await wait_for(mix.wanted)
	score._spacing = 1
	if mix._front >= 0:
		mix.decks[mix._front].seek(mix.decks[mix._front].stream.get_length()-0.25)
		await wait_for("")
		check(score._gap>=35.0 and score._gap<=75.0,"探索一曲结束后留白")
		score.advance("town","",5.0)
		check(mix.wanted=="","留白期间不抢播")
		settings.open()
		settings._choose_tab(2,true)
		settings._rows[-1]._set_value("morning",true)
		await wait_for("morning")
		settings.hide()
		await wait_for("")
		check(score._gap>0.0 and settings.music_preview=="", "关闭试听恢复留白")
		score.advance("host","",0.2)
		await wait_for("host")
		check(score._gap==0.0,"遇敌打断留白")
	await create_timer(0.2).timeout
	check(mix.decks.size()==2 and mix.unavailable.is_empty(), "双通道且无加载失败")
	AudioServer.remove_bus_effect(bus,0)
	# 无帧率上限时，两帧可能短于音频线程的一次混音。让最后的声部退场后再退出。
	mix.play("",0.08)
	await create_timer(0.25).timeout
	check(mix.decks.all(func(deck): return not deck.playing and deck.stream == null), "退出前释放声部")
	world.queue_free()
	await create_timer(0.15).timeout
	print("[配乐] 核对 %d 项，失败 %d" % [count, failures])
	print("[配乐] ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
