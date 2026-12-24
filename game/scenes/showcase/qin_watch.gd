extends Node3D
## 只在独立场景内装配站岗人物。沿用游戏试衣用待机、骨架与实物挂点。
const Attire := preload("res://scripts/world/world_outfit.gd")
const Motions := preload("res://action/animations/ias_refined.res")
const Carry := preload("res://action/scripts/carry_rig.gd")
const Profile := preload("res://action/scripts/carry_profile.gd")
@export_range(1,6) var rank := 5
@export_range(1,5) var weapon := 1
var _carry := Carry.new()

func _ready() -> void:
	var actor := Attire.BASE.instantiate()
	add_child(actor)
	Attire.apply(actor,Attire.uniform(rank),false)
	var anim: AnimationPlayer = actor.get_node("AnimationPlayer")
	var library := AnimationLibrary.new()
	library.add_animation("stand",Motions.get_animation("idle_empty"))
	anim.add_animation_library("watch",library)
	anim.play("watch/stand")
	anim.seek(rank*.28,true)
	_carry.setup(actor.get_node("ren/Skeleton3D"))
	var weapons := ["w_sword_t1"]
	if weapon==1:
		weapons.append(Profile.first("shield",""))
	else:
		weapons.append("w_spear_t1")
	_carry.present(weapons,"","","rear")
