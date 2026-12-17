extends SceneTree
const Outfit := preload("res://scripts/world/world_outfit.gd")
const Gear := preload("res://scripts/world/world_gear.gd")
const Money := preload("res://scripts/world/economy.gd")
var failures := 0

func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, note: String) -> void:
	if not condition:
		failures += 1
		print("[衣装] FAIL ", note)


func _run() -> void:
	var wallet := Money.new()
	var gear := Gear.new()
	_check(wallet.load_prices() and gear.setup(wallet), "读表")
	wallet.gold = 800000
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.position = Vector3(0, 1.4, 6.8)
	cam.look_at(Vector3(0, 1.03, 0))
	cam.fov = 25.0
	var light := DirectionalLight3D.new()
	root.add_child(light)
	light.rotation_degrees = Vector3(-40, -24, 0)
	light.light_energy = 1.35
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("77756e")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.6
	cam.environment = env
	for i in range(0, 7):
		var model := Outfit.BASE.instantiate() as Node3D
		root.add_child(model)
		model.position.x = (i - 3) * 0.90
		if i > 0:
			for prefix in ["helm", "body", "arm", "boot", "cloth"]:
				var id := "qin_%s_t%d" % [prefix, i]
				_check(gear.buy(id) and gear.put_on(id) and gear.worn(id) and gear.bag.count(id) == 0, "换上 " + id)
		var worn := gear.bag.equipped_by("player")
		Outfit.apply(model, worn)
		Outfit.apply(model, worn)
		var animation := model.get_node("AnimationPlayer") as AnimationPlayer
		var library := AnimationLibrary.new()
		library.add_animation("idle", preload("res://action/animations/idle_empty.tres"))
		animation.add_animation_library("pose", library)
		animation.play("pose/idle")
		animation.seek(0.3, true)
		_check(model.find_children("Wear_*", "MeshInstance3D", true, false).size() == worn.size(), "各槽只绑一个实例")
	var cost := gear.incoming()
	gear.damage_worn(3)
	var last := "qin_body_t6"
	_check(gear.condition(last) == 97 and gear.remove(last) and gear.put_on(last) and gear.condition(last) == 97, "脱换不恢复耐久")
	_check(gear.remove(last) and gear.add(last, 22) and gear.put_on(last) and gear.condition(last) == 22 and gear.condition(last, false) == 97, "同款耐久独立")
	_check(gear.repair(last) and gear.condition(last) == 80 and not gear.repair(last), "工坊修至八成")
	var original := gear.snapshot()
	var data: Dictionary = JSON.parse_string(JSON.stringify(original, "", true, true))
	_check(gear.restore(data), "存档解析")
	_check(gear.snapshot() == original, "恢复后库存与逐件耐久")
	_check(is_equal_approx(cost, gear.incoming()), "恢复后防护")
	_check(gear.sell(last, 2) and not gear.sell(last, 2) and gear.worn(last), "不出售身上装备")
	_check(gear.movement() == 0.9 and gear.incoming() < 1.0 and gear.weight() > 25.0, "负重、力量和防护")
	data.equipped["身"] = "qin_helm_t1"
	_check(not gear.restore(data) and gear.worn(last), "拒绝串槽坏档")
	for i in 4:
		await process_frame
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--look=") and DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			_check(root.get_texture().get_image().save_png(arg.trim_prefix("--look=")) == OK, "截图")
	print("[衣装] ", "PASS" if failures == 0 else "FAIL", " 30 件，防护后倍率=", cost, " 负重=", gear.weight())
	quit(0 if failures == 0 else 1)
