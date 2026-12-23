extends RefCounted
## 六种可编辑构件同源于 05_城垣与门阙.blend。城门、步道和斜坡以同一个墙顶高程拼合。
const TG := preload("res://scripts/terrain/terrain_gen.gd")
const Relief := preload("res://shaders/rammed_earth.gdshader")
const PIECES := ["cn_gate","cn_que","cn_wall_a","cn_wall_b","cn_wall_walk","cn_ramp"]
const WALK_INSET := 1.65
const RAMP_OFFSET := 38.0
const RAMP_RUN := 24.
const WALL_EDGE := 5.49
const GATE_HALF := 12.
const THRESHOLD := 3.47
static var _finish: ShaderMaterial


static func dress(mesh: Mesh) -> void:
	if mesh==null or mesh.get_surface_count()!=1 or mesh.surface_get_material(0)==_finish and _finish!=null:
		return
	if _finish==null:
		var noise := FastNoiseLite.new()
		noise.seed = 91817
		noise.frequency = .044
		noise.fractal_octaves = 5
		var map := NoiseTexture2D.new()
		map.width = 512
		map.height = 512
		map.seamless = true
		map.noise = noise
		_finish = ShaderMaterial.new()
		_finish.shader = Relief
		_finish.set_shader_parameter("grain",map)
	mesh.surface_set_material(0,_finish)


static func detail(parent: Node3D, parts: Array, pose: Transform3D, tag: String) -> void:
	var layers := 2 if parts[1]!=null and parts[0]!=null else 1
	for n in layers:
		var mi := MeshInstance3D.new()
		mi.name = tag+("_Near" if n==0 else "_Far")
		mi.mesh = parts[n] if parts[n]!=null else parts[1]
		mi.transform = pose
		if layers==2:
			if n==1:
				mi.visibility_range_begin = 151.
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			else:
				mi.visibility_range_end = 151.
		parent.add_child(mi)


static func passage(city, center: Vector3, yaw: float, factor: float) -> void:
	var basis := Basis(Vector3.UP,yaw)
	detail(city,city._mods.cn_gate,Transform3D(basis.scaled_local(Vector3.ONE*factor),center),"Gate")
	var width := GATE_HALF-THRESHOLD
	for side: float in [-1.,1.]:
		var pier := center+basis*Vector3(side*(THRESHOLD+width*.5),5.5,0.)*factor
		city._add_collider(pier,Vector3(width,11.,12.)*factor,yaw)
	city._add_collider(center+Vector3.UP*9.33*factor,Vector3(24.,3.67,12.3)*factor,yaw)
	city._add_collider(center+Vector3.UP*13.29*factor,Vector3(19.55,4.24,8.63)*factor,yaw)


static func towers(city, center: Vector3) -> void:
	for side: float in [-1.,1.]:
		var at := center+Vector3.RIGHT*side*12.
		detail(city,city._mods.cn_que,Transform3D(Basis(Vector3.UP,PI),at),"Que")
		city._add_collider(at+Vector3.UP*5.12,Vector3(9.18,10.96,9.18))
		city._add_collider(at+Vector3.UP*13.12,Vector3(9.1,5.1,9.1))


## 从门墩向两个方向各铺整段。收余量时沿墙均分，避免靠近城门和转角出现半块缺口。
static func lanes(city, base: Vector3, yaw: float, half: float, factor: float, gate: bool) -> void:
	var mesh: Mesh = city._mod("cn_wall_walk")
	var frame := Basis(Vector3.UP,yaw)
	var start := GATE_HALF*factor if gate else 0.
	var stop := half-7.5
	var count := maxi(1,ceili((stop-start)/12.))
	var width := (stop-start)/count
	var y := 11.*factor
	var depth := minf(1.,factor)
	for side: float in [-1.,1.]:
		var axis := frame.x*side
		for i in count:
			var pose := Transform3D(frame.scaled_local(Vector3(width/12.,1.,depth)),
					base+axis*(start+width*(i+.5))+Vector3.UP*(y-.183)-frame.z*WALK_INSET*depth)
			city._wall_panels.get_or_add(mesh,[]).append(pose)
		var outside := base+axis*((start+stop)*.5)+frame.z*4.98*factor
		city._add_collider(outside+Vector3.UP*(y+.399*factor),Vector3(stop-start,.806*factor,.88*factor),yaw)


## 高端贴住墙芯。低端取脚下真实地面，左右栏也随同一斜率旋转，防止空中台阶或地底阻挡。
static func ramps(city, site: Dictionary, base: Vector3, yaw: float, factor: float) -> void:
	var frame := Basis(Vector3.UP,yaw)
	var top := base+Vector3.UP*(11.*factor+.018)-frame.z*(WALL_EDGE*factor-.096)
	var center := Vector3(float(site.center.x),0.,float(site.center.z))
	var meters := 111320.*cos(deg_to_rad(float(site.lat)))
	for side: float in [-1.,1.]:
		var end := top+frame.x*RAMP_OFFSET*side
		var start := end-frame.z*RAMP_RUN
		var relative := start-center
		start.y = TG.height_ll(site.lon+relative.x/meters,site.lat-relative.z/110540.,0.)-.055
		var grade := (end.y-start.y)/11.
		var middle := (end+start)*.5
		var pose := Transform3D(Basis(Vector3.UP,yaw-PI*.5).scaled_local(Vector3(1.,grade,1.)),Vector3(middle.x,start.y,middle.z))
		detail(city,city._mods.cn_ramp,pose,"Ramp")
		var up := (end-start).normalized()
		var side_axis := up.cross(Vector3.UP).normalized()
		var normal := side_axis.cross(up)
		var slope := Basis(up,normal,side_axis)
		var length := end.distance_to(start)
		_causeway(city._body,frame,start,end.y-start.y)
		for sign_: float in [-1.,1.]:
			_ramp_shape(city._body,slope,middle+normal*(.35*grade)+side_axis*sign_*3.725,Vector3(length,.74*grade,.55))


## 坡身封底，左右不能钻入。顶端最后十几厘米收平，免得墙芯的直角先碰到脚踝。
static func _causeway(body: StaticBody3D, frame: Basis, start: Vector3, rise: float) -> void:
	var section := PackedVector3Array()
	for x: float in [-3.86,3.86]:
		section.append(Vector3(x,-1.85,0.))
		section.append(Vector3(x,0.,0.))
		section.append(Vector3(x,rise,RAMP_RUN-.17))
		section.append(Vector3(x,rise,RAMP_RUN+.04))
		section.append(Vector3(x,-1.85,RAMP_RUN+.04))
	var solid := ConvexPolygonShape3D.new()
	solid.points = section
	var node := CollisionShape3D.new()
	node.shape = solid
	node.transform = Transform3D(frame,start)
	body.add_child(node)


static func _ramp_shape(body: StaticBody3D, slope: Basis, at: Vector3, size: Vector3) -> void:
	var node := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	node.transform = Transform3D(slope,at)
	node.shape = shape
	body.add_child(node)


## 外侧马面沿用墙段的实际伸缩。和里坊共用分区，只在接近时启用碰撞。
static func outworks(districts, poses: Array) -> void:
	for pose: Transform3D in poses:
		var forward := pose.basis.z
		var depth := forward.length()
		var at := pose*Vector3(0.,4.7,8.70)
		var size := Vector3(8.8*pose.basis.x.length(),12.6*depth,6.45*depth)
		districts.add_box(at,size,atan2(forward.x,forward.z))
