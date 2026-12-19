extends RefCounted
## 只在入场时接管当前视口。原相机、灵魂观察、角色朝向和地图命中坐标保持不变。
const Palace := preload("res://scripts/ui/common/palace_ui.gd")
const SKY := &"sky"
const MAP := &"map"
var mode := &""
var lens: Camera3D
var _source: Camera3D
var _start: Transform3D
var _target: Basis
var _foot: Vector3
var _layers: Array[CanvasItem] = []
var _motion: Tween
var _complete: Callable


func begin(host: Node, kind: StringName, layers: Array, focus: Vector3, complete := Callable()) -> void:
	cancel()
	_source = host.get_viewport().get_camera_3d()
	if Palace.reduced_motion or not is_instance_valid(_source) or not _source.is_inside_tree():
		if complete.is_valid():
			complete.call()
		_source = null
		return
	mode = kind
	_complete = complete
	for item in layers:
		if item is CanvasItem:
			_layers.append(item)
	_start = _source.global_transform.orthonormalized()
	_foot = focus
	var ahead := -_start.basis.z
	var yaw := atan2(-ahead.x,-ahead.z)
	var pitch := deg_to_rad(81.0 if mode==SKY else -88.0)
	_target = Basis.from_euler(Vector3(pitch,yaw,0.0),EULER_ORDER_YXZ)
	lens = Camera3D.new()
	lens.name = "WheelCamera"
	lens.process_mode = Node.PROCESS_MODE_ALWAYS
	lens.top_level = true
	lens.cull_mask = _source.cull_mask
	lens.fov = _source.fov
	lens.keep_aspect = _source.keep_aspect
	lens.near = _source.near
	lens.far = _source.far
	lens.attributes = _source.attributes
	lens.environment = _source.environment
	lens.h_offset = _source.h_offset
	lens.v_offset = _source.v_offset
	host.add_child(lens)
	_frame(0.0)
	lens.make_current()
	_motion = host.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_motion.tween_method(_frame,0.0,1.0,0.70 if kind==MAP else 0.61)
	_motion.tween_callback(finish)


func _frame(t: float) -> void:
	var turn := smoothstep(0.0,0.85,t)
	var pos := _start.origin
	if mode == SKY:
		pos.y += 0.42*turn
	else:
		# 先过肩再升高。镜头离身时保持朝向，至头顶再把人物移到画面中心。
		var rise := smoothstep(0.0,1.0,t)
		var offset := Vector3(_foot.x-pos.x,0.0,_foot.z-pos.z)
		pos += offset*(0.96*rise)
		pos.y += 3.0*turn+117.0*rise*rise
	lens.global_transform = Transform3D(_start.basis.slerp(_target,turn),pos)
	lens.fov = lerpf(_source.fov,84.0 if mode==SKY else 61.0,turn)
	var opacity := smoothstep(0.46 if mode==SKY else 0.50,0.985,t)
	for item in _layers:
		if is_instance_valid(item):
			item.modulate.a = opacity


func finish() -> void:
	var done := _complete
	cancel()
	if done.is_valid():
		done.call()


func cancel() -> void:
	if _motion != null:
		_motion.kill()
		_motion = null
	for item in _layers:
		if is_instance_valid(item):
			item.modulate.a = 1.0
	_layers.clear()
	if is_instance_valid(lens):
		if lens.is_current() and is_instance_valid(_source) and _source.is_inside_tree():
			_source.make_current()
		lens.queue_free()
	lens = null
	_source = null
	mode = &""
	_complete = Callable()
