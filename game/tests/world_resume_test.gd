extends SceneTree
## 从战败的 v2 内存样本冷启动。无 --at 覆盖，正常走主场景的读档分支。
const Clock := preload("res://scripts/world/world_time.gd")
const START := 27 * Clock.YEAR + 555.125


class TestWorld extends "res://scripts/core/main.gd":
	func _load_game() -> Dictionary:
		var saved := WorldTime.new()
		saved.set_country("秦")
		saved.set_border("秦", "测试邻国")
		saved.meet("person", 20)
		saved.schedule("person", saved.minute + 60, "ill")
		saved.advance(27 * WorldTime.YEAR + 555.125 - saved.minute)
		saved.schedule("person", saved.minute + 30, "well")
		var data := {"v": 2, "lon": 108.71, "lat": 34.33, "x": 15.25, "z": 3.5,
				"y": -999.0, "yaw": 0.25, "soul": false, "t": saved.minute,
				"hero_health": 0.0, "defeated": true, "world_time": saved.snapshot()}
		return _migrate_save(JSON.parse_string(JSON.stringify(data, "", true, true)), 2)

	func _save_game() -> void:
		pass


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not (args.has("--fresh") and args.has("--start")):
		quit(2)
		return
	var world := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	world.set_script(TestWorld)
	root.add_child(world)
	current_scene = world
	var deadline := Time.get_ticks_msec() + 90000
	while Time.get_ticks_msec() < deadline and not paused:
		await process_frame
	if not paused:
		print("[读档苏醒] FAIL 未停在战败画面")
		quit(1)
		return
	await process_frame
	var clock: Clock = world.get("world_time")
	var player: CharacterBody3D = world.get("player")
	var screen: CanvasLayer = world.get("defeat_screen")
	var p := player.global_position
	var ok: bool = screen.visible and player.call("is_defeated") and not player.call("is_dead")
	ok = ok and absf(p.x - 15.25) < 0.5 and absf(p.z - 3.5) < 0.5 and p.y > 0
	ok = ok and clock.minute == START and clock.country == "秦" and clock.active_countries().size() == 2
	ok = ok and clock.person("person").age == 47 and clock.person("person").ill and clock.person("person").history.size() == 1
	print("[读档苏醒] 位置=", p, " 分钟=", clock.minute, " 预期=", START, " 已暂停=", paused, " 初检=", ok)
	for down in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = KEY_KP_ENTER
		ev.pressed = down
		Input.parse_input_event(ev)
		await process_frame
	ok = ok and not paused and not screen.visible and player.get("health") == 1 and player.is_processing_input()
	world.call("_do_wait", 1)
	var next: Dictionary = world.call("_save_snapshot")
	ok = ok and next.v == 5 and next.armies.groups.player.units.is_empty() and not next.defeated and is_equal_approx(next.hero_health, 1.0 + 50.0 / 168.0) and next.world_time.pending.is_empty()
	ok = ok and not clock.person("person").ill and clock.person("person").history.size() == 2
	ok = ok and absf(clock.country_minutes("测试邻国") - (clock.minute - Clock.START)) < 0.001
	print("[读档苏醒] ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
