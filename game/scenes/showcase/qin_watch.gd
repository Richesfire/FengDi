extends Node3D
## 风景中的站岗人物。沿用游戏试衣用待机、骨架与实物挂点。
const Attire := preload("res://scripts/world/world_outfit.gd")
const Motions := preload("res://action/animations/ias_refined.res")
const Carry := preload("res://action/scripts/carry_rig.gd")
const Profile := preload("res://action/scripts/carry_profile.gd")
@export_range(1,6) var rank := 5
@export_range(1,5) var weapon := 1
@export var civilian := false
@export var offset := 0.0
var _carry: Carry
var _bones: Skeleton3D
var _time := 0.

func _ready() -> void:
	var actor := Attire.BASE.instantiate()
	add_child(actor)
	if civilian:
		var actor_type := preload("res://scripts/settlements/recruit_actor.gd")
		var body: MeshInstance3D = actor.get_node("ren/Skeleton3D/Body")
		body.mesh = actor_type._dress(body.mesh,body.skin,clampi(rank,1,4),posmod(roundi(offset),3))
	else:
		Attire.apply(actor,Attire.uniform(rank),false)
	_bones = actor.get_node("ren/Skeleton3D")
	process_priority = 3
	_time = rank*.75+offset
	var anim: AnimationPlayer = actor.get_node("AnimationPlayer")
	var library := AnimationLibrary.new()
	library.add_animation("stand",Motions.get_animation("idle_empty"))
	anim.add_animation_library("watch",library)
	anim.play("watch/stand")
	anim.speed_scale = .87 + fposmod(_time,.3)
	anim.seek(fposmod(_time,anim.current_animation_length),true)
	if civilian:
		return
	_carry = Carry.new()
	_carry.setup(_bones)
	var weapons := ["w_sword_t1"]
	if weapon==1:
		weapons.append(Profile.first("shield",""))
	else:
		weapons.append("w_spear_t1")
	_carry.present(weapons,"","","rear")

func _process(delta: float) -> void:
	_time += delta
	var t := _time
	var look := smoothstep(.25,.82,sin(.62*t))*sin(.76*t+1.8)
	_turn("Head", Vector3.UP, .36*look)
	_turn("Chest", Vector3.UP, .083*look)
	if civilian:
		var say := smoothstep(-.15,.5,sin(1.26*t))
		_turn("Head",Vector3.RIGHT,.086*sin(4.9*t)*say)
		_turn("RightUpperArm",Vector3.RIGHT,-.18*say)
		_turn("RightLowerArm",Vector3.RIGHT,-(.73+.18*sin(4.1*t))*say)


func _turn(bone: String, axis: Vector3, angle: float) -> void:
	var idx := _bones.find_bone(bone)
	var pose := _bones.get_bone_global_pose(idx)
	pose.basis = Basis(axis,angle)*pose.basis
	_bones.set_bone_global_pose(idx,pose)
