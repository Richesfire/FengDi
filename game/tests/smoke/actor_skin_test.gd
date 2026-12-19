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
	_check(not horse.get_node("马").visible, "旧马网格隐藏")
	var coat := horse.get_node_or_null("Chestnut")
	_check(coat != null and coat.get_child_count() == 3, "栗马三档细节")
	if coat:
		for part: MeshInstance3D in coat.get_children():
			_check(part.get_node(part.skeleton) == horse and part.skin != null, "栗马绑定")
	_check(arena.get_node("Horse/RideBone").get_node(arena.get_node("Horse/RideBone").external_skeleton) == horse, "骑乘挂点")
	print("[外观] ", "PASS" if not errors else "FAIL", " editor=", Engine.is_editor_hint(), " 人物=", people, " 马匹=1")
	arena.queue_free()
	await process_frame
	quit(int(errors > 0))
