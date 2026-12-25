extends Node3D
## 仅作陈列，沿圆形跑道行进，不创建战斗单位或驾驶输入。
const Costume := preload("res://scripts/world/world_outfit.gd")
const MountSkin := preload("res://action/scripts/actor_skin.gd")
const Mount := preload("res://action/assets/models/horse.glb")
const Lower := preload("res://action/animations/ias_refined.res")
const Aim := preload("res://action/scripts/combat_aim.gd")
const Rig := preload("res://action/scripts/carry_rig.gd")
const Loadout := preload("res://action/scripts/loadout_motion.gd")
const Shot := preload("res://action/scripts/shot_cycle.gd")
const Flight := preload("res://action/scripts/carry_flight.gd")
const Profile := preload("res://action/scripts/carry_profile.gd")
const CYCLE := 3.36
@export var radius := 8.
@export var angle := 0.
@export var beats := 0.
@export var target := Vector3(0.,1.3,0.)
@export var rank := 2
var _elapsed := 0.
var _pair := Node3D.new()
var _human: Node3D
var _bones: Skeleton3D
var _archer: AnimationPlayer
var _aim := Aim.new()
var _rig := Rig.new()
var _bow := ""
var _arrows := ""
var _fetch: Loadout.Reach
var _dart := MeshInstance3D.new()
var _from := Vector3.ZERO
var _elapsed_shot := 0.
var _spent := false
var _nocked := Vector3.ZERO
var _target := Vector3.ZERO
var _speed := Vector3.ZERO
var _flying := false
var shots := 0

func _ready() -> void:
	add_child(_pair)
	var horse := Mount.instantiate() as Node3D
	_pair.add_child(horse)
	MountSkin.configure_horse(horse.get_node("ma/Skeleton3D"))
	var legs := horse.get_node("AnimationPlayer") as AnimationPlayer
	var gait := legs.get_animation("gallop").duplicate() as Animation
	gait.loop_mode = Animation.LOOP_LINEAR
	var strides := AnimationLibrary.new()
	strides.add_animation("gallop",gait)
	legs.add_animation_library("track",strides)
	legs.play("track/gallop",0.,.91)
	legs.seek(fposmod(beats,gait.length),true)
	_human = Costume.BASE.instantiate()
	_pair.add_child(_human)
	Costume.apply(_human,Costume.uniform(rank),false)
	_bones = _human.get_node("ren/Skeleton3D")
	_archer = _human.get_node("AnimationPlayer")
	_archer.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var moves := AnimationLibrary.new()
	var seat := Lower.get_animation("ride_gallop")
	for key in ["idle_weapon","ready","hold","release","recover"]:
		var clip := Shot.LIB.get_animation("fd_bow_"+key).duplicate() as Animation
		for i in range(clip.get_track_count()-1,-1,-1):
			if _lower(clip.track_get_path(i)):
				clip.remove_track(i)
		for i in seat.get_track_count():
			if _lower(seat.track_get_path(i)):
				seat.copy_track(i,clip)
		moves.add_animation(key,clip)
	_archer.add_animation_library("archery",moves)
	_bow = Profile.first("bow","w_bow_t1")
	_arrows = Profile.first("arrows","w_arrow_t1")
	_rig.setup(_bones)
	_rig.present([_bow,_arrows],_bow,"","rear")
	_fetch = Loadout.arrow_reach("rear",_arrows)
	_aim.setup(_bones,_bones.find_bone("Spine"),_bones.find_bone("Chest"))
	_dart.mesh = Rig.ARROW
	_dart.visible = false
	add_child(_dart)
	_process(0.)


static func _lower(path:NodePath) -> bool:
	var bone := String(path.get_concatenated_subnames())
	return bone=="Hips" or "Leg" in bone or "Foot" in bone or "Toe" in bone


func _process(delta:float) -> void:
	_elapsed += delta
	var theta := angle+_elapsed*PI/CYCLE
	_pair.position = radius*Vector3(sin(theta),0.,cos(theta))
	_pair.rotation.y = PI*.5+theta
	var horse := _pair.get_child(0) as Node3D
	var back := horse.get_node("ma/Skeleton3D") as Skeleton3D
	var saddle := back.get_bone_global_pose(back.find_bone("spine.005"))
	var rest := back.get_bone_global_rest(back.find_bone("spine.005"))
	_human.position = Vector3(.4896,.016+(saddle.origin.y-rest.origin.y)*.76,.015)
	if _bow.is_empty() or _arrows.is_empty():
		return
	var t := fposmod(_elapsed+beats,CYCLE)
	var pose := "idle_weapon"
	var start := 0.
	var fetch := t < .70
	if t >= 2.14:
		pose = "recover"
		start = 2.14
	elif t >= 1.91:
		pose = "release"
		start = 1.91
	elif t >= 1.33:
		pose = "hold"
		start = 1.33
	elif not fetch:
		pose = "ready"
		start = .70
	var key := "archery/"+pose
	if _archer.current_animation!=key:
		_archer.play(key)
	_archer.seek(minf(t-start,_archer.current_animation_length),true)
	var weight := smoothstep(.43,1.25,t)*(1.-smoothstep(2.15,2.94,t))
	_aim.turn = Vector2(1.57,-.103)*weight
	_aim.balance_torso = true
	_aim.sight("bow",weight,to_global(target)-_bones.global_position-Vector3.UP*2.12)
	_fetch.time = minf(1.,t/.70)*_fetch.duration
	_aim.fetch_ammo(_fetch if fetch else null,_rig)
	var loose := t >= 1.91+Shot.release_time("bow")
	var pull := Shot.draw_amount(pose,t-start,loose)
	_rig.fetched.visible = (_fetch.time>=_fetch.contact and fetch) or pose=="ready" or pull>0.
	_rig.draw_string(_bow,pull)
	_aim.nock_arrow(_rig,_bow,pull)
	if not loose:
		_spent = false
		if pose=="hold" or pose=="release":
			# 附件保留了上一轮骨架求值后的真实握点。用当前马的变换补上随骑移动。
			var arrow := _rig.fetched as MeshInstance3D
			_nocked = _pair.to_local(arrow.to_global(Vector3.RIGHT*Rig.ARROW.get_aabb().end.x))
	elif not _spent:
		_spent = true
		shots += 1
		_elapsed_shot = 0.
		_from = _pair.transform*_nocked
		_target = target+Vector3(0,.095*sin(shots*2.04),0)
		_speed = Flight.velocity_for(_from,_target,"bow",true)
		_flying = true
		_dart.show()
	if _flying:
		_elapsed_shot += delta
		var end := _from.distance_to(_target)/_speed.length()
		var axis := (_speed+Flight.GRAVITY*_elapsed_shot).normalized()
		var tip := Flight.step(_from,_speed,minf(end,_elapsed_shot))
		if _elapsed_shot>=end:
			tip = _target-axis*.15
			_flying = false
		_dart.transform = Flight.at_tip(tip,axis,1.,_dart.mesh.get_aabb().end.x)
