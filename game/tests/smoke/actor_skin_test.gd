extends SceneTree
## 在普通场景树和编辑器环境中分别检查独立动作场的九个人与一匹马。
const Outfit := preload("res://scripts/world/world_outfit.gd")
const Arena := preload("res://action/scenes/main.tscn")
var errors := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL ", message)
		errors += 1


func _run() -> void:
	# 先独立打开 GLB，避免场景里的换装逻辑掩盖白模回退。
	var raw := preload("res://action/assets/models/character.glb").instantiate()
	var body_source := raw.get_node("ren/Skeleton3D/Body") as MeshInstance3D
	_check(body_source.mesh.surface_get_array_len(0) > 10000 and body_source.skin.get_bind_count() == 20, "实装基础人网格")
	var cloth := body_source.mesh.surface_get_material(0) as StandardMaterial3D
	_check(cloth != null and cloth.albedo_texture != null and cloth.normal_texture != null, "基础人贴图")
	var clips := raw.get_node("AnimationPlayer") as AnimationPlayer
	var sword := 0
	for clip in clips.get_animation_list():
		if clip.begins_with("s_"):
			sword += 1
	_check(sword == 41, "双手剑完整导出")
	raw.free()
	var arena := Arena.instantiate()
	root.add_child(arena)
	await process_frame
	var people := 0
	var base := Outfit._fitted_piece("RenBody")
	for actor in arena.get_children():
		var rig := actor.get_node_or_null("CharacterRig/character") if actor.name == &"Player" else actor.get_node_or_null("Model")
		if rig == null or not rig.has_node("ren/Skeleton3D"):
			continue
		var sk := rig.get_node("ren/Skeleton3D") as Skeleton3D
		var body := sk.get_node("Body") as MeshInstance3D
		_check(base != null and body.mesh == base and body.visible, str(actor.name) + " 基础人物")
		_check(sk.has_node("RenKnot") and sk.has_node("RenFeet"), str(actor.name) + " 发髻与足部")
		_check(sk.find_bone("RightHand") >= 0 and sk.find_bone("LeftHand") >= 0, "动作骨架")
		people += 1
	_check(people == 9, "主角与八名陪练")
	var horse := arena.get_node("Horse/Model/ma/Skeleton3D") as Skeleton3D
	_check(horse.get_bone_count() == 61 and not horse.has_node("马"), "直接使用无马具栗马")
	var previous := 100000
	var end := 0.0
	for level in 3:
		var part := horse.get_node_or_null("FD_Ma_LOD%d" % level) as MeshInstance3D
		_check(part != null and part.visible, "栗马三档细节")
		if not part:
			continue
		_check(part.get_node(part.skeleton) == horse and part.skin != null and part.skin.get_bind_count() == 61, "栗马绑定")
		var coat := part.mesh.surface_get_material(0) as StandardMaterial3D
		_check(coat != null and coat.albedo_texture != null and coat.normal_texture != null, "栗马毛色与法线")
		var count: int = part.mesh.surface_get_array_index_len(0)
		_check(count < previous and count >= 6000, "马体细节递减")
		_check(part.visibility_range_begin == end, "栗马切换距离连续")
		previous = count
		end = part.visibility_range_end
	_check(end == 0.0, "远景马体可见")
	_check(arena.get_node("Horse/RideBone").get_node(arena.get_node("Horse/RideBone").external_skeleton) == horse, "骑乘挂点")
	var wagon := preload("res://scripts/army/march_wagon.gd").new()
	arena.add_child(wagon)
	wagon.setup(1)
	var draft := wagon._horse.get_node("ma/Skeleton3D") as Skeleton3D
	for i in 3:
		var tow := draft.get_node("FD_Ma_LOD%d" % i) as MeshInstance3D
		var ride := horse.get_node("FD_Ma_LOD%d" % i) as MeshInstance3D
		_check(tow.mesh == ride.mesh and tow.visibility_range_begin == ride.visibility_range_begin and tow.visibility_range_end == ride.visibility_range_end, "牵引马共用三档网格与距离")
	print("[外观] ", "PASS" if not errors else "FAIL", " editor=", Engine.is_editor_hint(), " 人物=", people, " 马匹=1")
	arena.queue_free()
	await process_frame
	quit(int(errors > 0))
