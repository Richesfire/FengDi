extends RefCounted
## 来自 61 骨栗马的实际支撑相。收蹄后再次接地才触发，避免原地待机时重复敲击。
signal landed(leg: int, sound: int, pitch: float, gain: float)
const Events := preload("res://action/scripts/sound_events.gd")
const SOUNDS := preload("res://assets/actors/ma_hoof.res")
const Dust := preload("res://action/scripts/horse_dust.gd")
var _horse: CharacterBody3D
var _sk: Skeleton3D
var _feet := PackedInt32Array()
var _height := PackedFloat32Array()
var _raised := 0
var _rng := RandomNumberGenerator.new()
var _dust: Dust
var _audio: Array[AudioStreamPlayer3D] = []


func bind(body: CharacterBody3D, rig: Skeleton3D) -> void:
	_horse = body
	_sk = rig
	for key in ["f_hoof.L","f_hoof.R","r_hoof.L","r_hoof.R"]:
		var bone := rig.find_bone(key)
		_feet.append(bone)
		_height.append(rig.get_bone_global_rest(bone).origin.y)
		if AudioServer.get_driver_name() != "Dummy":
			var player := AudioStreamPlayer3D.new()
			player.unit_size = 5.0
			player.max_distance = 28.0
			player.max_db = -5.0
			body.add_child(player)
			_audio.append(player)
	if DisplayServer.get_name() != "headless":
		_dust = Dust.new()
		_dust.bind(body)


func _strike(i: int, point: Vector3) -> void:
	var gait: String = _horse._last_gait
	if gait == "idle" or gait.begins_with("fd_horse") or gait == "jump":
		return
	var force := smoothstep(1.7,11.5,absf(_horse.speed))
	var skid: bool = gait in ["quick_stop","rein_halt"] and _horse.speed > 1.75
	if gait in ["land","land_run","quick_start","rear"] or skid:
		force = maxf(force,.86)
	if _dust and force > .045:
		_dust.impact(point,force)
	var id := _rng.randi_range(6,7) if skid else _rng.randi_range(0,2) + (3 if i >= 2 else 0)
	var pitch := _rng.randf_range(.93,1.06) - .055 * force
	var gain: float = _horse.hoof_volume_db - (1.0 - force)*6.0 + _rng.randf_range(-1.5,0.0)
	# 主角的循环步态和落地由地表音效接管。起停、勒缰和独立场景保留逐蹄声。
	# 只切换声音来源，扬尘和 landed 信号始终由真实触地驱动。
	var director := Events.listener(_horse)
	if not _audio.is_empty() and _horse.hoof_volume_db > -60.0 and (not director or not director.covers_hoof(_horse)):
		var player := _audio[i]
		player.bus = &"Effects" if director else &"Master"
		player.global_position = point
		player.stream = SOUNDS.get_stream(id)
		player.pitch_scale = pitch
		player.volume_db = gain
		player.play()
	landed.emit(i,id,pitch,gain)


func advance(dt: float) -> void:
	if _dust:
		_dust.advance(dt)
	if not _horse.has_rider or not _horse.is_visible_in_tree():
		_raised = 0
		return
	# 在移动前读取上个物理帧已求值的骨骼，避免高速时扬尘点超前一帧。
	for i in 4:
		var foot := _sk.get_bone_global_pose(_feet[i]).origin
		var clearance := foot.y - _height[i]
		if clearance > .045 or _horse._jumping:
			_raised |= 1 << i
		elif clearance <= .012 and _raised & (1 << i) and _horse.is_on_floor():
			_raised &= ~(1 << i)
			_strike(i,_sk.global_transform * foot - _horse._ground_up * _height[i])
