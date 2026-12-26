extends RefCounted
## 地面保留整座城的远灯。只让近处几盏灯照亮人物、柱子和屋檐，白天不建光源。
const Joinery := preload("res://scripts/settlements/town_joinery.gd")
const CELL := 36.
const LIMIT := [0,6,10]
var _cells := {}
var _active := {}
var _spare: Array[OmniLight3D] = []
var _target := {}
var _eye := Vector3.INF
var _budget := 0


static func _cell(point: Vector3) -> Vector2i:
	return Vector2i(floori(point.x/CELL),floori(point.z/CELL))


## 与合批共用模型变换，坡地支座、旋转后的门面和灯芯的高度都已计入。
static func collect(cells: Dictionary, key: String, poses: Array, offset := Vector3.ZERO) -> void:
	if key!="cn_lantern" and not Joinery.LIGHTS.has(key):
		return
	var fixture: Vector3 = Joinery.LIGHTS.get(key,Vector3.ZERO)
	for pose: Transform3D in poses:
		if key=="cn_lantern":
			var wick := offset+pose*Vector3(0.,3.235,0.)
			cells.get_or_add(_cell(wick),[]).append(wick)
		else:
			for side: float in [-1.,1.]:
				var wick := offset+pose*Vector3(side*fixture.x,fixture.y-.445,fixture.z)
				cells.get_or_add(_cell(wick),[]).append(wick)


func set_street(cells: Dictionary) -> void:
	_clear()
	_cells = cells


func _clear() -> void:
	for lamp: OmniLight3D in _active.values():
		lamp.hide()
		_spare.append(lamp)
	_active.clear()
	_target.clear()
	_eye = Vector3.INF
	_budget = 0


func _nearest(eye: Vector3, budget: int) -> void:
	_target.clear()
	_eye = eye
	_budget = budget
	var ranked := []
	var home := _cell(eye)
	for z in range(-1,2):
		for x in range(-1,2):
			for p: Vector3 in _cells.get(home+Vector2i(x,z),[]):
				var r2 := p.distance_squared_to(eye)
				if r2<CELL*CELL:
					# 交界处稍微优先保留既有光源，避免左右摇头时反复换灯。
					ranked.append([r2*(.85 if _active.has(p) else 1.),p])
	ranked.sort_custom(func(a,b): return a[0]<b[0])
	for entry: Array in ranked:
		_target[entry[1]] = true
		if _target.size()>=budget:
			break


func _acquire(owner: Node3D) -> OmniLight3D:
	if not _spare.is_empty():
		return _spare.pop_back()
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.,.619,.285)
	lamp.light_specular = .54
	lamp.omni_range = 6.9
	lamp.omni_attenuation = 1.42
	lamp.shadow_enabled = false
	lamp.light_bake_mode = Light3D.BAKE_DISABLED
	owner.add_child(lamp)
	return lamp


func illuminate(owner: Node3D, eye: Vector3, quality: int, night: float, delta: float) -> void:
	var budget: int = LIMIT[quality]
	if night<=.001 or budget==0 or _cells.is_empty():
		if _budget>0:
			_clear()
		return
	if _budget!=budget or eye.distance_squared_to(_eye)>1.44:
		_nearest(eye,budget)
	var fade := 1.-exp(-maxf(0.,delta)*9.)
	for p: Vector3 in _active.keys():
		if _target.has(p):
			continue
		var lamp: OmniLight3D = _active[p]
		lamp.light_energy *= 1.-fade
		if lamp.light_energy<.055 or eye.distance_squared_to(p)>CELL*CELL or _active.size()>budget:
			lamp.hide()
			_spare.append(lamp)
			_active.erase(p)
	for p: Vector3 in _target:
		var lamp: OmniLight3D = _active.get(p)
		if lamp==null:
			if _active.size()>=budget:
				continue
			lamp = _acquire(owner)
			lamp.position = p
			lamp.light_energy = 0.
			lamp.show()
			_active[p] = lamp
		var energy := 3.85*night*(1.-smoothstep(18.,CELL,p.distance_to(eye)))
		lamp.light_energy = lerpf(lamp.light_energy,energy,fade)
