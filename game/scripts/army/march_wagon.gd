extends StaticBody3D
## 按实有车号显示。原点在车轴正下方，局部 +Z 为前进方向；牵引马不注册可骑乘的 horse 组。
const HORSE := preload("res://action/assets/models/horse.glb")
const RADIUS := 0.63
const TRACK := 0.91
const DRAW := 2.73
const OAK := Color("8d5a34")
const PINE := Color("b37e48")
const DARK := Color("4b3122")
const IRON := Color("3d3c38")
const BRASS := Color("c39a5f")
const RED := Color("883e29")
const ROPE := Color("c5a268")
static var _frame: ArrayMesh
static var _rim: ArrayMesh
static var _parcels: ArrayMesh
static var _coat: ArrayMesh
var number := 0
var _wheels: Array[MeshInstance3D] = []
var _horse: Node3D
var _clip: AnimationPlayer
var _load: MeshInstance3D
var _animal: StaticBody3D
var _build: SurfaceTool
var _last_heading := Vector2.ZERO
var revolutions := 0.0


func setup(index: int) -> void:
	number = index
	name = "Wagon%d" % index
	if _frame == null:
		_frame = _bed()
		_rim = _wheel()
		_parcels = _bundles()
	_mesh(_frame,Vector3.ZERO)
	for side: float in [-1.0,1.0]:
		_wheels.append(_mesh(_rim,Vector3(TRACK*side,RADIUS,0)))
	_load = _mesh(_parcels,Vector3.ZERO)
	_horse = HORSE.instantiate() as Node3D
	add_child(_horse)
	_horse.position = Vector3(0,0,DRAW)
	_horse.scale = Vector3.ONE * 0.935
	_clip = _horse.get_node("AnimationPlayer")
	var library := AnimationLibrary.new()
	for key in [&"idle",&"walk",&"trot",&"gallop"]:
		var anim := _clip.get_animation(key).duplicate() as Animation
		anim.loop_mode = Animation.LOOP_LINEAR
		library.add_animation(key,anim)
	_clip.remove_animation_library(&"")
	_clip.add_animation_library(&"",library)
	_clip.play(&"idle")
	_clip.advance(0.0)
	var coat := _horse.find_children("*","MeshInstance3D",true,false)[0] as MeshInstance3D
	if _coat == null or _coat.get_surface_count() == 0:
		_coat = _horse_mesh(coat.mesh)
	coat.mesh = _coat
	# 车厢和拉车马分别挡路。牵引马不提供上马交互，也不能隔着马头打开车厢。
	collision_layer = 1
	collision_mask = 0
	_solid(self,Vector3(0,0.78,-0.065),Vector3(1.84,1.46,2.34))
	_animal = StaticBody3D.new()
	_animal.collision_mask = 0
	add_child(_animal)
	_solid(_animal,Vector3(0,0.81,DRAW),Vector3(0.78,1.57,2.25))


func _solid(body: StaticBody3D, at: Vector3, dimensions: Vector3) -> void:
	var box := BoxShape3D.new()
	box.size = dimensions
	var solid := CollisionShape3D.new()
	solid.shape = box
	solid.position = at
	body.add_child(solid)


func activate(value: bool) -> void:
	visible = value
	collision_layer = 1 if value else 0
	_animal.collision_layer = collision_layer
	_clip.active = value


func loaded(value: bool) -> void:
	_load.visible = value


func _mesh(shape: Mesh,where: Vector3) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = shape
	m.position = where
	add_child(m)
	return m


func place(axle: Vector2, heading: Vector2, surface: Callable, meters: float, speed: float) -> void:
	var r := Vector2(heading.y, -heading.x)
	var left := axle-r*TRACK
	var right := axle+r*TRACK
	var hitch := axle+heading*DRAW
	var a := float(surface.call(left.x,left.y))
	var b := float(surface.call(right.x,right.y))
	var h := float(surface.call(hitch.x,hitch.y))
	var y := (a+b)*0.5
	var across := Vector3(right.x-left.x,b-a,right.y-left.y).normalized()
	var fwd := Vector3(heading.x*DRAW,h-y,heading.y*DRAW).normalized()
	var up := fwd.cross(across).normalized()
	var axis := Basis(up.cross(fwd).normalized(), up, fwd)
	global_transform = Transform3D(axis,Vector3(axle.x,y,axle.y))
	_horse.global_position = Vector3(hitch.x,h,hitch.y)
	var turn := 0.0 if _last_heading == Vector2.ZERO else _last_heading.angle_to(heading)
	_last_heading = heading
	for i in _wheels.size():
		_wheels[i].rotate_x((meters + turn * (-TRACK if i == 0 else TRACK))/RADIUS)
	revolutions += meters/(TAU*RADIUS)
	var gait := &"idle" if speed < 0.08 else &"walk" if speed < 2.4 else &"trot" if speed < 7.2 else &"gallop"
	if _clip.current_animation != gait:
		_clip.play(gait,0.21)
	_clip.speed_scale = 1.0 if gait == &"idle" else clampf(speed/(1.9 if gait == &"walk" else 4.8 if gait == &"trot" else 10.2),0.38,1.5)


func _material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.86
	return m


func _horse_mesh(base: Mesh) -> ArrayMesh:
	var res := ArrayMesh.new()
	for s in base.get_surface_count():
		var data := base.surface_get_arrays(s)
		var positions: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		var tint := PackedColorArray()
		for p in positions:
			var color := Color("916346") if p.y > 0.7 else Color("604434")
			if p.y<0.19 or p.z< -1.025 or (p.y>1.47 and absf(p.x)<0.052 and p.z<0.8):
				color = Color("302620")
			elif p.z>1.27 and p.y<1.75:
				color = Color("4e3b32")
			elif p.z>1.0 and absf(p.x)<0.035:
				color = Color("d8c7a5")
			tint.append(color)
		data[Mesh.ARRAY_COLOR] = tint
		res.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,data)
		res.surface_set_material(s,_material())
	return res


func _begin() -> void:
	_build = SurfaceTool.new()
	_build.begin(Mesh.PRIMITIVE_TRIANGLES)
	_build.set_material(_material())


func _finish() -> ArrayMesh:
	_build.index()
	var result := _build.commit()
	_build = null
	return result


func _face(a: Vector3,b: Vector3,c: Vector3,d: Vector3,tint: Color) -> void:
	_build.set_color(tint)
	_build.set_normal((b-a).cross(c-a).normalized())
	for v in [a,c,b,a,d,c]:
		_build.add_vertex(v)


func _block(p: Vector3, size_: Vector3, color: Color, axis := Basis.IDENTITY) -> void:
	var x := axis.x*size_.x*0.5
	var y := axis.y*size_.y*0.5
	var z := axis.z*size_.z*0.5
	for sign_: float in [-1.0,1.0]:
		var a := p+x*sign_
		_face(a-y-z*sign_,a+y-z*sign_,a+y+z*sign_,a-y+z*sign_,color)
		var b := p+y*sign_
		_face(b-x-z*sign_,b-x+z*sign_,b+x+z*sign_,b+x-z*sign_,color)
		var c := p+z*sign_
		_face(c-x-y*sign_,c+x-y*sign_,c+x+y*sign_,c-x+y*sign_,color)


func _beam(a: Vector3,b: Vector3,width: float,color: Color) -> void:
	var forward := (b-a).normalized()
	var up := Vector3.UP if absf(forward.y)<0.99 else Vector3.RIGHT
	_block((a+b)*0.5,Vector3(width,width,a.distance_to(b)),color,Basis.looking_at(forward,up,true))


func _bed() -> ArrayMesh:
	_begin()
	_block(Vector3(0,RADIUS,0),Vector3(2.06,0.145,0.145),DARK)
	for i in 8:
		_block(Vector3(0,0.812,-1.066+i*0.28),Vector3(1.48,0.082,0.272),PINE if i%2 else OAK)
	for side: float in [-1.0,1.0]:
		_block(Vector3(0.45*side,0.73,-0.07),Vector3(0.115,0.12,2.49),DARK)
		_beam(Vector3(side*0.53,0.76,0.68),Vector3(side*0.38,1.025,DRAW+0.51),0.073,OAK)
		for z in [-1.178,-0.46,0.34,1.02]:
			_block(Vector3(0.712*side,1.126,z),Vector3(0.081,0.69,0.08),DARK)
			for y in [0.913,1.329]:
				_block(Vector3(0.762*side,y,z),Vector3(0.018,0.036,0.038),BRASS)
		for j in 3:
			_block(Vector3(side*0.648,0.949+j*0.166,-0.079),Vector3(0.059,0.144,2.191),OAK if j!=1 else RED)
			_block(Vector3(0,0.949+j*0.166,side*1.117-0.079),Vector3(1.316,0.14,0.057),PINE if j==1 else OAK)
		_block(Vector3(side*0.68,1.423,-0.08),Vector3(0.106,0.071,2.36),PINE)
		_block(Vector3(0,1.418,side*1.109-0.08),Vector3(1.387,0.072,0.09),DARK)
		# 套索沿马肩贴合，马具与主角坐骑使用各自的网格。
		_beam(Vector3(side*0.384,0.998,DRAW+0.37),Vector3(side*0.245,1.29,DRAW+0.13),0.055,DARK)
		_beam(Vector3(side*0.26,1.30,DRAW+0.155),Vector3(side*0.093,1.39,DRAW+0.16),0.064,RED)
		_beam(Vector3(side*0.367,1.028,DRAW+0.38),Vector3(side*0.288,1.039,DRAW+0.63),0.043,DARK)
		_beam(Vector3(side*0.29,1.04,DRAW+0.63),Vector3(0,1.063,DRAW+0.74),0.042,DARK)
		_block(Vector3(side*0.38,1.018,DRAW+0.38),Vector3(0.094,0.088,0.086),BRASS)
		_beam(Vector3(side*0.214,1.034,DRAW+0.60),Vector3(side*0.532,1.25,1.03),0.016,ROPE)
	_block(Vector3(0,1.39,DRAW+0.145),Vector3(0.221,0.066,0.087),DARK)
	return _finish()


func _ring(inner: float,outer: float,span: float,tint: Color) -> void:
	var h := Vector3.RIGHT*span*0.5
	for i in 28:
		var a := Vector3(0,cos(TAU*i/28.0),sin(TAU*i/28.0))
		var b := Vector3(0,cos(TAU*(i+1)/28.0),sin(TAU*(i+1)/28.0))
		_face(a*outer-h,b*outer-h,b*outer+h,a*outer+h,tint)
		_face(a*inner+h,b*inner+h,b*inner-h,a*inner-h,tint)
		_face(a*inner+h,a*outer+h,b*outer+h,b*inner+h,tint)
		_face(a*inner-h,b*inner-h,b*outer-h,a*outer-h,tint)


func _wheel() -> ArrayMesh:
	_begin()
	_ring(0.53,0.603,0.09,OAK)
	_ring(0.601,RADIUS,0.101,IRON)
	_ring(0.052,0.119,0.24,DARK)
	_ring(0.038,0.085,0.262,BRASS)
	_block(Vector3.ZERO,Vector3(0.28,0.091,0.091),IRON)
	for i in 12:
		var r := Basis(Vector3.RIGHT,TAU*i/12.0)
		_block(r.y*0.325,Vector3(0.056,0.471,0.039),PINE,r)
	return _finish()


func _bundles() -> ArrayMesh:
	_begin()
	for i in 3:
		var p := Vector3(-0.232 if i%2==0 else 0.191,1.23,-0.784+i*0.684)
		_block(p,Vector3(0.73,0.734,0.592),[Color("a89971"),Color("61674f"),Color("926f41")][i])
		for side: float in [-1.0,1.0]:
			_block(p+Vector3(side*0.219,0.025,0),Vector3(0.033,0.718,0.615),ROPE)
		_block(p+Vector3(0,0.372,0),Vector3(0.738,0.028,0.034),DARK)
	return _finish()
