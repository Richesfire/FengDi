extends "res://tests/gameplay/campaign_scene_test.gd"
## 检查角色编辑、临时预览、同一人物的换装和按键隔离。
const Identity := preload("res://scripts/world/player_identity.gd")
const Keys := preload("res://scripts/input/bindings.gd")


func _run() -> void:
	var flags := OS.get_cmdline_user_args()
	if not (flags.has("--start") and flags.has("--fresh") and flags.has("--choose-origin")):
		quit(2)
		return
	for a in flags:
		if a.begins_with("--book-shots="):
			_shots = a.trim_prefix("--book-shots=")
	if DisplayServer.get_name()=="headless":
		root.size = Vector2i(1366,768)
	_world = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(_world)
	current_scene = _world
	var until := Time.get_ticks_msec()+115000
	while Time.get_ticks_msec()<until and (_world.boot_layer!=null or _world.journey==null or not _world.recruit_dialog.visible):
		await process_frame
	if not check(is_instance_valid(_world.journey) and _world.recruit_dialog.visible,"完整新局"):
		quit(1)
		return
	_ctl = _world.journey
	_book = _ctl.book
	_game = _world.campaign
	_hero = _world.player
	await _click("Origin1",_world.recruit_dialog)
	await _click("ConfirmOrigin",_world.recruit_dialog)
	await create_timer(.56).timeout
	var initial := _game.snapshot()
	var equipment := _game.gear.snapshot()
	var avatar := _hero.get_node("CharacterRig/character") as Node3D
	var path := ^"ren/Skeleton3D/Body"
	var mesh := avatar.get_node(path) as MeshInstance3D
	var original := mesh.mesh
	var baseline := original.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array
	await _tap(KEY_V)
	await create_timer(.27).timeout
	if not check(is_instance_valid(_book.editor) and _book.editor.mode=="face","V进入容貌页"):
		quit(1)
		return
	var edit := _book.editor
	await _shot("Face")
	await _click("Shuffle",edit)
	check(edit.draft!=_game.identity.face and _game.gear.snapshot()==equipment,"随机仅动预览")
	await _click("Undo",edit)
	check(edit.draft==_game.identity.face,"撤销整组调整")
	await _click("Shuffle",edit)
	await _tap(KEY_ESCAPE)
	check(_game.identity==Identity.initial() and not _book.visible and mesh.mesh==original and not paused,"取消不影响角色")
	await _tap(KEY_V)
	await create_timer(.33).timeout
	edit = _book.editor
	var presets := [48,41,65,16,-35,33,52,44,20,-24,-20]
	for n in 3:
		await _click("FacialGroup"+str(n),edit)
		for row: Array in edit._sliders:
			var value: int = presets[Identity.SHAPES.find(row[0])]
			row[1].value = value
			check(edit.draft[row[0]]==value,"调整"+row[0])
		if n==0:
			await _click("skin2",edit)
	await _click("FacialGroup3",edit)
	await _click("knot2",edit)
	await _click("beard2",edit)
	await _click("hair2",edit)
	await _frames(8)
	var beard := ^"ren/Skeleton3D/FacialHair"
	var draft := edit.draft.duplicate()
	check(edit.preview._actor.has_node(beard) and edit.preview._actor.get_node(beard).visible and edit.preview._actor.get_node(path).mesh!=original,"须髯与脸型可见")
	await _shot("Changed")
	await _click("Profile",edit)
	await _frames()
	await _shot("Profile")
	await _click("Front",edit)
	await _click("ApplyIdentity",edit)
	await _frames(5)
	check(not _book.visible and _game.identity.face==draft and not paused and _hero.is_processing_input(),"完成后恢复操控")
	check(mesh.mesh!=original and mesh.get_blend_shape_count()==5 and avatar.has_node(beard) and avatar.get_node(beard).visible,"世界人物换脸且保留握姿")
	var moved := 0
	var rendered: PackedVector3Array = mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for i in baseline.size():
		if baseline[i].distance_squared_to(rendered[i])>.000000001:
			moved += 1
			if baseline[i].y<1.58:
				check(false,"不改变颈部以下顶点")
				break
	check(moved>600,"脸部有效变化："+str(moved))
	check(original.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]==baseline,"共享底模未受改脸污染")
	await _tap(KEY_I)
	await create_timer(.3).timeout
	check(_book._preview.face==draft and _book._preview._actor.has_node(beard),"行囊显示本人")
	await _click("Outfit_war")
	check(_book.edit_set=="war" and _book._preview._actor.has_node(beard),"切试装保留须发")
	await _shot("BagOutfit")
	await _tap(KEY_ESCAPE)
	await _tap(KEY_B)
	await create_timer(.29).timeout
	if not check(_book.page=="flag" and is_instance_valid(_book.editor),"B 进入旗帜，军务已在信息"):
		quit(1)
		return
	edit = _book.editor
	await _click("Mark8",edit)
	await _click("field0",edit)
	await _click("ink5",edit)
	await _click("Swap",edit)
	check(edit.draft.field==5 and edit.draft.ink==0 and edit.draft.mark==8,"切纹与换色互换")
	await _click("Undo",edit)
	edit._sliders[0][1].value = 94
	await _frames(5)
	await _shot("Flag")
	var chosen := edit.draft.duplicate()
	await _click("ApplyIdentity",edit)
	await _frames(4)
	check(_game.identity.flag==chosen and _game.gear.snapshot()==equipment and _game.identity.face==draft,"确认仅影响军旗")
	var saved := _game.snapshot()
	var test := saved.duplicate(true)
	test.identity.face["脸宽"] = 109
	check(not _game.restore(test) and _game.snapshot()==saved,"非法脸型不部分写入")
	test = saved.duplicate(true)
	test.identity.flag.mark = 200
	check(not _game.restore(test) and _game.snapshot()==saved,"非法旗纹拒绝")
	check(_game.restore(initial) and _game.identity==Identity.initial(),"无外观字段的旧档有默认外观")
	check(_game.restore(JSON.parse_string(JSON.stringify(saved,"",true,true))) and _game.identity.flag==chosen and _game.identity.face==draft,"重读战役保存造型")
	for id in ["face","banner"]:
		check(Keys.bind(id,KEY_H,true),"允许自定义 "+id)
		await _tap(KEY_V if id=="face" else KEY_B)
		check(not _book.visible,"旧键不触发 "+id)
		await _tap(KEY_H)
		check(_book.visible and _book.page==("face" if id=="face" else "flag"),"新键触发 "+id)
		await _tap(KEY_H)
		check(not _book.visible and not _world._soul,"同键取消 "+id)
		Keys.reset()
	print("[容貌旗帜] 核对 ",_checks," 项，失败 ",_errors)
	print("[容貌旗帜] ","PASS" if _errors==0 else "FAIL")
	quit(0 if _errors==0 else 1)
