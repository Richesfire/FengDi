extends RefCounted
## 老城建网格只有一层瓦面，山墙与出檐之间能直接透天。按原构件的檐口截面补上
## 封檐、博风板、梁枋和门灯。每种构件只做一次，仍由同一个 MultiMesh、一个表面绘制。
## 截面依次是屋面半宽、出檐半深、檐高、脊高（米），进深均包含飘出的檐口。
const ROOFS := {
	"cn_house_a":Vector4(4.8,4.05,3.2,5.4),
	"cn_house_c":Vector4(4.6,4.1,6.,8.1),
	"cn_house_d":Vector4(4.,3.5,2.8,4.6),
	"cn_house_e":Vector4(3.,3.,2.6,4.2),
	"cn_ward_gate":Vector4(4.,2.6,4.2,6.4),
	"cn_yard_gate":Vector4(2.,.7,3.6,4.35),
	"cn_market_gate":Vector4(5.4,2.3,5.6,6.5),
	"cn_market_tower":Vector4(4.,2.9,7.,9.),
	"cn_warehouse_gate":Vector4(5.,3.8,4.5,6.5),
	"cn_shop":Vector4(4.,3.7,3.4,5.2),
	"cn_inn":Vector4(5.9,5.8,6.5,9.5),
	"cn_wine_house":Vector4(5.,4.8,4.5,7.),
	"cn_workshop":Vector4(4.,3.6,3.,4.6),
	"cn_post":Vector4(4.,3.1,3.,4.4),
	"cn_well_pavilion":Vector4(1.5,1.95,3.,4.),
	"cn_hall":Vector4(6.9,4.9,4.,6.2),
	"cn_shrine":Vector4(3.,3.6,3.,4.2),
	"cn_palace_hall":Vector4(16.6,10.,9.,14.),
	"cn_temple":Vector4(6.,5.4,4.2,6.6),
	"cn_yamen":Vector4(13.2,7.2,4.5,7.4),
	"cn_yamen_s":Vector4(11.,6.,4.2,6.8),
	"cn_barracks":Vector4(12.,4.7,3.,4.8),
	"cn_armory":Vector4(10.,6.8,4.,6.),
	"cn_granary_l":Vector4(8.,5.8,4.6,7.),
	"cn_paifang":Vector4(3.,.9,5.5,6.5),
	"cn_corridor":Vector4(3.,2.5,3.4,4.6),
	"cn_drum_tower":Vector4(4.,5.2,12.,16.),
	"cn_watch_tower":Vector4(3.,4.,12.,14.),
}
# 门前灯具与檐下柱子对齐，不能挂在通行净空内。对称的两个挂点取 x 绝对值。
const LIGHTS := {
	"cn_ward_gate":Vector3(2.06,3.86,2.37),
	"cn_inn":Vector3(4.57,3.57,5.10),
	"cn_wine_house":Vector3(4.20,2.82,4.21),
	"cn_shop":Vector3(3.61,3.25,3.34),
	"cn_workshop":Vector3(3.23,2.85,3.32),
	"cn_post":Vector3(2.74,2.88,2.89),
	"cn_market_gate":Vector3(4.63,5.47,2.06),
	"cn_temple":Vector3(5.15,4.06,5.06),
	"cn_yamen":Vector3(6.15,4.4,6.71),
	"cn_yamen_s":Vector3(5.07,4.1,5.65),
	"cn_palace_hall":Vector3(11.72,5.6,11.32),
}
# UV 第一行的第 4 格以后给新增构件使用，保留旧图集已有的 4×4 种建材。
const BEAM := Vector2(1.125,.125)
const LACQUER := Vector2(1.375,.125)
const LAMP := Vector2(1.625,.125)
const TILE_END := Vector2(1.875,.125)
const CLOTH := Vector2(2.125,.125)
const BRONZE := Vector2(2.375,.125)
const SOFFIT := Vector2(2.625,.125)
const CLAY := Vector2(2.875,.125)
const STONE := Vector2(.125,.375)
const CORD := Vector2(3.125,.125)
const WELL := Vector2(3.375,.125)
# 原模型正面门板的半宽、槛高、楣高及外表面 Z。窗扇中心以半边位置记录，另一侧镜像。
const DOORS := {
	"cn_inn":Vector4(1.6,.35,2.90,4.82),
	"cn_post":Vector4(1.,.20,2.30,2.32),
	"cn_house_a":Vector4(.65,0.,2.20,3.60),
	"cn_house_c":Vector4(.65,0.,2.20,3.60),
	"cn_house_d":Vector4(.60,.15,2.10,2.98),
	"cn_workshop":Vector4(1.10,.20,2.40,2.82),
}
var _v: PackedVector3Array
var _n: PackedVector3Array
var _uv: PackedVector2Array
var _idx: PackedInt32Array


static func supported(key: String) -> bool:
	return key in ROOFS or key in ["cn_stall","cn_market","cn_stable","cn_lantern","cn_stele"]


func build(key: String, source: Mesh) -> Mesh:
	if source.get_surface_count()!=1 or source.surface_get_primitive_type(0)!=Mesh.PRIMITIVE_TRIANGLES:
		return source
	var data := source.surface_get_arrays(0)
	if data[Mesh.ARRAY_TEX_UV]==null or data[Mesh.ARRAY_INDEX]==null:
		return source
	_v = data[Mesh.ARRAY_VERTEX]
	_n = data[Mesh.ARRAY_NORMAL]
	_uv = data[Mesh.ARRAY_TEX_UV]
	_idx = data[Mesh.ARRAY_INDEX]
	# 同样的旧图集格在灯罩、坊门匾和石碑上各有用途，不能把它们当作民宅窗纸。
	if key in ["cn_lantern","cn_ward_gate","cn_stele"]:
		for i in _uv.size():
			if Vector2i(_uv[i]*4.)==Vector2i.ONE:
				_uv[i] = LAMP if key=="cn_lantern" else BRONZE
	var roof: Vector4 = ROOFS.get(key,Vector4.ZERO)
	if roof.x>0.:
		_eaves(roof)
		if key in ["cn_house_d","cn_house_e","cn_workshop"]:
			var y := 2.4 if key=="cn_workshop" else 2.1
			var door_x := 1.1 if key=="cn_workshop" else .6
			var z := 2.83 if key=="cn_workshop" else roof.y-.51
			_box(Vector3(0,y,z),Vector3(door_x*2.+.34,.14,.14),BEAM)
			for side: float in [-1.,1.]:
				_box(Vector3(side*door_x,y*.5+.08,z),Vector3(.115,y-.16,.115),BEAM)
		if key in ["cn_ward_gate","cn_yard_gate"]:
			_gateway(key,roof)
	elif key in ["cn_market","cn_stable","cn_stall"]:
		_market(key)
	if key=="cn_well_pavilion":
		_windlass()
	var coarse := _idx.duplicate()
	_front(key)
	if key in LIGHTS:
		var spot: Vector3 = LIGHTS[key]
		for side: float in [-1.,1.]:
			_lamp(Vector3(spot.x*side,spot.y,spot.z))
	if key=="cn_stall":
		for side: float in [-1.,1.]:
			_jar(Vector3(1.4*side,1.05,.94),.165)
		_jar(Vector3(-.08,1.05,1.),.215)
	elif key=="cn_well_pavilion":
		_vessel()
	# 补件和原网格同一批次、同一套材质。最小的釉陶、灯芯在屏幕上变小时单独退去。
	var lod := {}
	if _idx.size()>coarse.size():
		lod[.16] = coarse
	var surface := []
	surface.resize(Mesh.ARRAY_MAX)
	surface[Mesh.ARRAY_VERTEX] = _v
	surface[Mesh.ARRAY_NORMAL] = _n
	surface[Mesh.ARRAY_TEX_UV] = _uv
	surface[Mesh.ARRAY_INDEX] = _idx
	var ao := PackedVector2Array()
	ao.resize(_v.size())
	ao.fill(Vector2(roof.z,roof.y))
	surface[Mesh.ARRAY_TEX_UV2] = ao
	var merged := ArrayMesh.new()
	merged.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,surface,[],lod)
	merged.surface_set_material(0,source.surface_get_material(0))
	return merged


func _front(key: String) -> void:
	if key in DOORS:
		_door(0.,DOORS[key],key not in ["cn_house_d","cn_workshop"])
	match key:
		"cn_house_a":
			_window(2.6,1.65,3.58,1.3,1.3)
		"cn_house_c":
			_window(2.7,1.6,3.58,1.2,1.2)
			_window(2.6,4.75,3.43,1.4,1.3)
			_window(0.,4.75,3.43,1.4,1.3)
		"cn_house_d":
			_window(2.6,1.4,2.98,1.4,1.)
		"cn_inn":
			_window(4.4,1.85,4.82,2.4,1.5)
			_window(4.,5.,4.98,2.,1.4)
			_window(0.,5.,4.98,2.,1.4)
		"cn_wine_house":
			_window(3.4,4.1,4.02,2.,1.)
			_window(0.,4.1,4.02,2.,1.)
		"cn_post":
			_window(2.8,1.5,2.30,1.2,1.)
		"cn_barracks":
			for x: float in [-9.,-3.,3.,9.]:
				_door(x,Vector4(.7,.25,2.4,3.82),true)
			_window(6.,1.65,3.82,2.2,1.1)
			_window(0.,1.65,3.82,2.2,1.1)


func _window(x: float, y: float, z: float, w: float, h: float) -> void:
	for sign_x: float in [-1.,1.]:
		var p := Vector3(x*sign_x,y,z+.019)
		_box(p-Vector3.UP*(h*.5),Vector3(w+.20,.091,.15),BEAM)
		_box(p+Vector3.UP*(h*.5),Vector3(w+.105,.079,.085),BEAM)
		for edge: float in [-.5,.5]:
			_box(p+Vector3.RIGHT*w*edge,Vector3(.076,h,.081),BEAM)
		if w>1.6:
			_box(p,Vector3(.057,h,.072),BEAM)
		if x==0.:
			break


func _door(x: float, r: Vector4, frame: bool) -> void:
	var middle := Vector3(x,(r.y+r.z)*.5,r.w)
	var width := r.x*2.
	var height := r.z-r.y
	if frame:
		_box(Vector3(x,r.z,r.w),Vector3(width+.43,.169,.195),BEAM)
		_box(Vector3(x,r.z+.092,r.w+.025),Vector3(width+.55,.045,.225),LACQUER)
		for side: float in [-1.,1.]:
			_box(middle+Vector3.RIGHT*side*r.x,Vector3(.15,height,.173),BEAM)
	_box(middle+Vector3.BACK*.012,Vector3(.025,height,.032),SOFFIT)
	for side: float in [-1.,1.]:
		var pull := middle+Vector3(.124*side,-.028,.036)
		_box(pull,Vector3(.114,.141,.035),BRONZE)
		_box(pull+Vector3(0.,.018,.031),Vector3(.052,.043,.067),BRONZE)
		var pivot := pull+Vector3(0.,-.046,.056)
		for j in 10:
			var a := Vector2.from_angle(float(j)*TAU/10.)
			var b := Vector2.from_angle(float(j+1)*TAU/10.)
			var u := Vector3(a.x,a.y,0.)
			var v := Vector3(b.x,b.y,0.)
			_quad(pivot+u*.057,pivot+v*.057,pivot+v*.076,pivot+u*.076,Vector3.BACK,BRONZE)


func _eaves(r: Vector4) -> void:
	var w := r.x
	var d := r.y
	var e := r.z
	var ridge := r.w
	var girth := clampf(.035*w,.108,.21)
	for side: float in [-1.,1.]:
		var z := side*d
		# 瓦当面压在檐枋上方。下方暗面封住原先透天的三角缝。
		_box(Vector3(0.,e-girth*.59,z-side*.095),Vector3(2.*w,.90*girth,.175),BEAM)
		_box(Vector3(0.,e+.008,z-side*.065),Vector3(2.*w,.077,.13),TILE_END)
		_quad(Vector3(-w,e-.115,z),Vector3(w,e-.115,z),
				Vector3(w,ridge-.115,0),Vector3(-w,ridge-.115,0),Vector3.DOWN,SOFFIT)
		for end: float in [-1.,1.]:
			var a := Vector3(w*end,ridge+.034,0.)
			var b := Vector3(w*end,e+.045,z)
			var lower := Vector3.DOWN*minf(.57,(ridge-e)*.48)
			_quad(a,b,b+lower,a+Vector3.DOWN*girth*1.2,Vector3.RIGHT*end,BEAM)
			_quad(a,b,b+Vector3.LEFT*end*.098,a+Vector3.LEFT*end*.098,Vector3.UP,TILE_END)
			# 下托木从柱头挑出，收在原有屋面以内。
			if w>2.5 and d>1.:
				_box(Vector3((w-.39)*end,e-.20,z*.88),Vector3(.22,.18,minf(.74,d*.24)),BEAM)


func _gateway(key: String, r: Vector4) -> void:
	var big := key=="cn_ward_gate"
	var offset := 2.06 if big else 1.37
	var front := 2.14 if big else .29
	var y := 3.68 if big else 2.77
	_box(Vector3(0,y,front),Vector3(r.x*1.94,.23,.30),LACQUER)
	_box(Vector3(0,y-.16,front),Vector3(r.x*1.86,.085,.26),BEAM)
	for side: float in [-1.,1.]:
		var x := side*offset
		_box(Vector3(x,y*.5,front-.04),Vector3(.245,y,.225),LACQUER)
		_box(Vector3(x,.205,front-.04),Vector3(.35,.41,.34),Vector2(.125,.375))
		_box(Vector3(x,y-.35,front),Vector3(.44,.19,.32),BEAM)
		_box(Vector3(x,y-.245,front),Vector3(.75,.11,.39),LACQUER)
		if big:
			_box(Vector3(side*3.61,2.05,2.025),Vector3(.14,3.3,.145),BEAM)


func _lamp(at: Vector3) -> void:
	_box(at-Vector3.UP*.135,Vector3(.028,.30,.028),BRONZE)
	_box(at-Vector3.UP*.445,Vector3(.295,.355,.295),LAMP)
	for h: float in [.25,.64]:
		_box(at-Vector3.UP*h,Vector3(.37,.049,.37),BEAM)
	_box(at-Vector3.UP*.721,Vector3(.065,.12,.065),LACQUER)


func _market(key: String) -> void:
	var r: Vector3 = {"cn_stall":Vector3(2.,2.05,1.85),"cn_market":Vector3(6.5,2.45,3.9),
			"cn_stable":Vector3(3.3,2.50,2.4)}[key]
	_box(Vector3(0,r.y-.065,r.z-.08),Vector3(r.x*2.,.14,.16),BEAM)
	if key=="cn_stable":
		return
	var count := roundi(r.x*2.)
	var width := r.x*2./count
	for i in count:
		var x := -r.x+i*width+.01
		var z := r.z-.04
		var b := r.y-.34-.057*sin(3.6*i)
		_quad(Vector3(x,r.y-.1,z),Vector3(x+width-.02,r.y-.1,z),
				Vector3(x+width-.04,b+.025,z-.065),Vector3(x+.01,b,z-.036),Vector3.BACK,CLOTH)


## 原亭的井台 2×2 米，高 .8 米。辘轳与井绳只占井台上方，四周保持通行。
func _windlass() -> void:
	for side: float in [-1.,1.]:
		_box(Vector3(0.,.866,.855*side),Vector3(2.06,.132,.35),STONE)
		_box(Vector3(.855*side,.866,0.),Vector3(.35,.132,1.36),STONE)
		_box(Vector3(.836*side,1.361,0.),Vector3(.147,1.05,.172),LACQUER)
		_box(Vector3(.836*side,1.034,0.),Vector3(.236,.215,.29),BEAM)
		_box(Vector3(.836*side,1.756,0.),Vector3(.168,.048,.19),BRONZE)
		_rod(Vector3(.38*side,1.671,0.),Vector3(.444*side,1.671,0.),.163,BEAM)
	_quad(Vector3(-.7,.806,-.7),Vector3(.7,.806,-.7),Vector3(.7,.806,.7),
			Vector3(-.7,.806,.7),Vector3.UP,WELL)
	_rod(Vector3(-.984,1.671,0.),Vector3(1.03,1.671,0.),.061,BEAM)
	_rod(Vector3(-.386,1.671,0.),Vector3(.386,1.671,0.),.119,CORD)
	_rod(Vector3(-.088,1.686,.117),Vector3(-.088,.81,.117),.014,CORD)
	_box(Vector3(1.021,1.501,0.),Vector3(.072,.388,.063),BEAM)
	_rod(Vector3(1.00,1.338,0.),Vector3(1.292,1.338,0.),.04,BEAM)


func _vessel() -> void:
	var at := Vector3(-.51,.932,.849)
	_rod(at,at+Vector3.UP*.305,.151,BEAM,false)
	_rod(at+Vector3.UP*.025,at+Vector3.UP*.046,.158,BRONZE)
	_rod(at+Vector3.UP*.253,at+Vector3.UP*.275,.158,BRONZE)
	_rod(at+Vector3.UP*.278,at+Vector3.UP*.286,.149,WELL)
	for s: float in [-1.,1.]:
		_rod(at+Vector3(s*.149,.253,0.),at+Vector3(s*.114,.463,0.),.012,CORD)
	_rod(at+Vector3(-.12,.463,0.),at+Vector3(.12,.463,0.),.022,BEAM)


func _rod(start: Vector3, end: Vector3, radius: float, finish: Vector2, closed := true) -> void:
	var axis := (end-start).normalized()
	var a := (Vector3.UP if absf(axis.y)<.8 else Vector3.RIGHT).cross(axis).normalized()*radius
	var b := axis.cross(a)
	for i in 10:
		var u := a*cos(i*TAU/10.)+b*sin(i*TAU/10.)
		var v := a*cos((i+1)*TAU/10.)+b*sin((i+1)*TAU/10.)
		_quad(start+u,end+u,end+v,start+v,u+v,finish)
		if closed:
			# 两个扇形端盖共用相邻圆周，不能让井绳穿过轴心。
			_tri(start,start+u,start+v,-axis,finish)
			_tri(end,end+v,end+u,axis,finish)


func _tri(a: Vector3,b: Vector3,c: Vector3,n: Vector3,finish: Vector2) -> void:
	var index := _v.size()
	_v.append_array(PackedVector3Array([a,b,c]))
	_idx.append_array(PackedInt32Array([index,index+1,index+2]))
	for k in 3:
		_n.append(n)
		_uv.append(finish)


func _jar(at: Vector3, radius: float) -> void:
	var ring := [Vector2(.62,0.),Vector2(1.,.94),Vector2(.87,1.44),Vector2(.48,1.81),Vector2(.57,1.96)]
	for i in 8:
		var a := Vector3(sin(i*PI*.25),0.,cos(i*PI*.25))
		var b := Vector3(sin((i+1)*PI*.25),0.,cos((i+1)*PI*.25))
		for j in range(1,ring.size()):
			var bottom: Vector2 = ring[j-1]*radius
			var top: Vector2 = ring[j]*radius
			_quad(at+a*bottom.x+Vector3.UP*bottom.y,at+b*bottom.x+Vector3.UP*bottom.y,
					at+b*top.x+Vector3.UP*top.y,at+a*top.x+Vector3.UP*top.y,a+b,CLAY)


func _box(p: Vector3, size: Vector3, finish: Vector2) -> void:
	var radius := size*.5
	for axis in 3:
		var a := Vector3.ZERO
		var b := Vector3.ZERO
		var c := Vector3.ZERO
		a[axis] = radius[axis]
		b[(axis+1)%3] = radius[(axis+1)%3]
		c[(axis+2)%3] = radius[(axis+2)%3]
		for side: float in [-1.,1.]:
			var o := p+a*side
			_quad(o-b-c,o+b-c,o+b+c,o-b+c,a*side,finish)


func _quad(a: Vector3,b: Vector3,c: Vector3,d: Vector3,outside: Vector3,finish: Vector2) -> void:
	var i := _v.size()
	var n := (d-a).cross(b-a).normalized()
	_v.append_array(PackedVector3Array([a,b,c,d]))
	if n.dot(outside)<0.:
		n = -n
		_idx.append_array(PackedInt32Array([i,i+2,i+1,i,i+3,i+2]))
	else:
		_idx.append_array(PackedInt32Array([i,i+1,i+2,i,i+2,i+3]))
	for k in 4:
		_n.append(n)
		_uv.append(finish)
