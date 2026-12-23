extends Control
## 独立预览。只在换装或拖动时渲染一帧，试穿不修改玩家的背包和动作。
const Outfit := preload("res://scripts/world/world_outfit.gd")
const Barding := preload("res://action/scripts/horse_barding.gd")
const SkinTools := preload("res://action/scripts/actor_skin.gd")
const HUMAN_SIZE := Vector2i(510, 760)
const MOUNT_SIZE := Vector2i(680, 584)
const Rig := preload("res://action/scripts/carry_rig.gd")
const Profile := preload("res://action/scripts/carry_profile.gd")
const MOVES := preload("res://action/animations/ias_single.res")
const POLE_MOVES := preload("res://action/animations/ias_pole.res")
const TWO_POLE_MOVES := preload("res://action/animations/ias_polearm.res")
const LANCE_MOVES := preload("res://action/animations/ias_lance.res")
const EXTRA := preload("res://action/animations/ias_extra.res")
const BASE_MOTIONS := preload("res://action/animations/ias_refined.res")
var _view: SubViewport
var _actor: Node3D
var _horse: Node3D
var _horse_angle := -0.92
var _drag := false
var face := {}
var closeup := false
var large := false
var mount_frame := 3.02
var _equipped := {}
var _angle := -0.53
var rig := Rig.new()
var _anim: AnimationPlayer
var _cam: Camera3D


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_DRAG
	_view = SubViewport.new()
	_view.size = HUMAN_SIZE
	_view.own_world_3d = true
	_view.transparent_bg = true
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_view.msaa_3d = Viewport.MSAA_2X
	add_child(_view)
	var display := TextureRect.new()
	display.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	display.mouse_filter = Control.MOUSE_FILTER_IGNORE
	display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	display.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	display.texture = _view.get_texture()
	add_child(display)
	var cam := Camera3D.new()
	_cam = cam
	_view.add_child(cam)
	cam.position = Vector3(0, 1.24, 4.5)
	cam.look_at(Vector3(0, 0.99, 0))
	cam.fov = 27.0
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("ffebd0")
	env.ambient_light_energy = 0.58
	cam.environment = env
	for spec in [[Vector3(-35, -32, 0), Color("ffebd2"), 1.42], [Vector3(-25, 145, 0), Color("b5d5ff"), 1.65]]:
		var light := DirectionalLight3D.new()
		_view.add_child(light)
		light.rotation_degrees = spec[0]
		light.light_color = spec[1]
		light.light_energy = spec[2]
	_actor = Outfit.BASE.instantiate()
	_view.add_child(_actor)
	rig.setup(_actor.get_node("ren/Skeleton3D"))
	var anim := _actor.get_node("AnimationPlayer") as AnimationPlayer
	_anim = anim
	var library := AnimationLibrary.new()
	library.add_animation(&"idle", BASE_MOTIONS.get_animation("idle_empty"))
	library.add_animation(&"side", MOVES.get_animation("dsj_idle_weapon"))
	library.add_animation(&"back", BASE_MOTIONS.get_animation("s_idle_weapon"))
	library.add_animation(&"pole", POLE_MOVES.get_animation("fd_pole_idle_weapon"))
	library.add_animation(&"polearm", TWO_POLE_MOVES.get_animation("fd_polearm_idle_weapon"))
	library.add_animation(&"lance", LANCE_MOVES.get_animation("fd_lance_idle_weapon"))
	for kind in ["bow", "throw"]:
		library.add_animation(kind, EXTRA.get_animation("fd_" + kind + "_idle_weapon"))
	library.add_animation(&"crossbow", preload("res://action/animations/ias_combat.res").get_animation(&"fd_crossbow_idle_weapon"))
	anim.add_animation_library(&"fitting", library)
	anim.play(&"fitting/idle")
	anim.seek(0.32, true)
	anim.pause()
	_show_pose()


func fit(garments: Dictionary, current := "", shield := "", quiver := "waist", bags := []) -> void:
	if is_instance_valid(_horse) and _horse.visible:
		_horse.hide()
		_actor.show()
		_view.size = HUMAN_SIZE
		_cam.projection = Camera3D.PROJECTION_PERSPECTIVE
		_cam.position = Vector3(0, 1.24, 4.5)
		queue_redraw()
	_equipped = garments.duplicate()
	if not face.is_empty():
		_actor.set_meta("fd_face",face)
	Outfit.apply(_actor, _equipped, false)
	var rack := []
	for key in ["武1", "武2", "武3", "武4"]:
		if _equipped.has(key):
			rack.append(_equipped[key])
	var kind := Profile.style(current, shield != "")
	var stance := "idle"
	if kind in ["bow", "crossbow", "throw"]:
		stance = kind
	elif kind == "side":
		stance = "side"
	elif kind in ["pole", "lance", "polearm"]:
		stance = Profile.pole_style(current, shield != "")
	elif kind == "back":
		stance = "back"
	_anim.play("fitting/" + stance)
	_anim.seek(0.32, true)
	_anim.pause()
	rig.bags = bags
	rig.present(rack, current, shield if current == "" or Profile.accepts_shield(current) else "", quiver)
	var tall := rack.any(func(id): return Profile.kind(id) == "pole")
	_cam.fov = 42.0 if tall else (30.0 if not rack.is_empty() else 27.0)
	if large:
		_cam.fov = 43.5 if tall else (27.5 if not rack.is_empty() else 25.4)
	_cam.look_at(Vector3(0,1.42 if tall and large else 1.32 if tall else 0.99,0))
	if closeup:
		_cam.position = Vector3(0,1.76,1.08)
		_cam.look_at(Vector3(0,1.69,0))
		_cam.fov = 29.
		_view.size = Vector2i(740,850)
	_show_pose()


## 只在第一次查看马甲时加载马，同一窗口内复用。切回人物时保留两边各自的旋转角。
func fit_mount(garments: Dictionary, id: String) -> void:
	_equipped = garments.duplicate()
	if not is_instance_valid(_horse):
		_horse = (load("res://action/assets/models/horse.glb") as PackedScene).instantiate()
		_horse.name = "FittingHorse"
		_view.add_child(_horse)
		SkinTools.configure_horse(_horse.get_node("ma/Skeleton3D"))
		var gait := _horse.get_node("AnimationPlayer") as AnimationPlayer
		gait.play(&"idle")
		gait.seek(gait.current_animation_length * .4, true)
		gait.pause()
	_actor.hide()
	_horse.show()
	if _view.size != MOUNT_SIZE:
		_view.size = MOUNT_SIZE
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.position = Vector3(0,1.83,5.0)
	_cam.look_at(Vector3(0,1.05,0))
	_cam.size = mount_frame
	Barding.attach(_horse.get_node("ma/Skeleton3D"), id)
	_show_pose()
	queue_redraw()


func shows_mount() -> bool:
	return is_instance_valid(_horse) and _horse.visible


func _show_pose() -> void:
	if shows_mount():
		_horse.rotation.y = _horse_angle
	else:
		_actor.rotation.y = _angle
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_drag = event.pressed
		accept_event()
	elif event is InputEventMouseMotion and _drag:
		if shows_mount():
			_horse_angle = wrapf(_horse_angle + event.relative.x * 0.016, -PI, PI)
			queue_redraw()
		else:
			_angle = wrapf(_angle + event.relative.x * 0.016, -PI, PI)
		_show_pose()
		accept_event()


func _draw() -> void:
	if closeup:
		return
	if shows_mount():
		var factor := minf(size.x / MOUNT_SIZE.x, size.y / MOUNT_SIZE.y)
		var mid := size * .5 + Vector2.DOWN * (factor * MOUNT_SIZE.y * 1.02 / mount_frame)
		var span := (.20 + absf(sin(_horse_angle)) * .24) * MOUNT_SIZE.x * factor * 3.02 / mount_frame
		draw_set_transform(mid,0,Vector2(1,.14))
		for i in range(12,0,-1):
			draw_circle(Vector2.ZERO, span * i / 12.0, Color("0b0a0711"))
		return
	if large:
		draw_set_transform(Vector2(size.x * .50, size.y * (.844 if _cam and _cam.fov>32 else .942)), 0, Vector2(1.0,.19))
		for i in range(13,0,-1):
			draw_circle(Vector2.ZERO, 10.6*i, Color("0b0a0710"))
		return
	var center := Vector2(size.x * 0.5, size.y * 0.47)
	var radius := size.x * 0.46
	draw_circle(center, radius, Color("97764313"))
	for r in [radius, radius - 6.0]:
		draw_arc(center, r, 0, TAU, 96, Color("af885c48"), 1.0, true)
	for i in 28:
		var dir := Vector2.from_angle(TAU * i / 28.0)
		draw_line(center + dir * (radius - (10 if i % 7 == 0 else 5)), center + dir * radius, Color("c59a616a"), 1.0, true)
	draw_set_transform(Vector2(size.x * 0.5, size.y * 0.944), 0, Vector2(1.0, 0.175))
	draw_circle(Vector2.ZERO, 71.0, Color("0a070548"))
	draw_circle(Vector2.ZERO, 54.0, Color("0a070557"))
