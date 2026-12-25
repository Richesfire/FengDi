extends Control
## 路面离屏缓存，视角改变只重投影。图记及人物始终正立。
const Town := preload("res://scripts/settlements/city.gd")
const Kit := preload("res://scripts/settlements/settlement_kit.gd")
const TG := preload("res://scripts/terrain/terrain_gen.gd")
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Field := preload("res://scripts/ui/common/field_ink.gd")
const FRAME := Vector2(280,192)
const CENTER := Vector2(140,110)
const RADII := Vector2(132,84)
# 前方多留 14 像素视野，扩大反投影缓存，旋转时仍留出滤波边距。
const PIVOT := Vector2(256,256)
const FLAT := .68
const TILT := .36
const SCALE := 123.0
var _stamp := SubViewport.new()
var _surface := Control.new()
var _lens := TextureRect.new()
var _film := ShaderMaterial.new()
func _reach() -> float:
	return PIVOT.x/_ppm

func project_offset(offset: Vector2, edge := 1.0) -> Vector2:
	var v := (offset*_ppm).rotated(_yaw)
	var plane := v*Vector2(1,FLAT)
	var mag := (plane/RADII).length()
	return CENTER + plane/maxf(1.0-TILT*v.y/RADII.x,mag/edge)

var street: Node
var local_view := false
var _span := 1200.0
var _ppm := SCALE / 1200.0
var _ward := TextureRect.new()
var _services: Array = []
var _street_id := ""
const GRID := 68
const VIEW := Rect2(Vector2.ZERO,PIVOT*2)
var _pitch := PIVOT.x*2*1200.0/(SCALE*GRID)
var goal := Vector2.ZERO
var last_route_update := Vector2.INF
var _party := Vector2.ZERO
var _title := ""
var _base: ImageTexture
var _sample_center := Vector2.INF
var _roads := TextureRect.new()
var _marks := Control.new()
var _arrow := Control.new()
var _ground: Node3D
var _origin := Vector2.ZERO
var _yaw := 0.0
var _wanted_yaw := 0.0
var _eye := Vector2.ZERO
var _cities := PackedVector2Array()
var _gates := PackedVector2Array()
var _local := Vector2.ZERO
var _scene := -1


func set_route(offset: Vector2, title: String, pos: Vector2, party: Vector2) -> void:
	last_route_update = pos
	if offset==goal and _title==title and _party==party: return
	goal = offset
	_party = party
	_title = title
	_marks.queue_redraw()
	_arrow.queue_redraw()

func _ready() -> void:
	size = FRAME
	_stamp.size = Vector2i(PIVOT*2)
	_stamp.disable_3d = true
	_stamp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_stamp)
	_stamp.add_child(_surface)
	_surface.size = PIVOT*2
	_surface.draw.connect(_draw_surface)
	_lens.texture = _stamp.get_texture()
	_lens.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_film.shader = preload("res://shaders/field_lens.gdshader")
	_film.set_shader_parameter("shape",Vector4(CENTER.x,CENTER.y,RADII.x,RADII.y))
	_film.set_shader_parameter("tilt",Vector2(FLAT,TILT))
	_film.set_shader_parameter("frame_size",FRAME)
	_lens.material = _film
	mouse_filter = MOUSE_FILTER_IGNORE
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_roads.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_roads.stretch_mode = TextureRect.STRETCH_SCALE
	_roads.hide()
	_ward.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_ward.hide()
	var wash := Shader.new()
	wash.code = """
shader_type canvas_item;
render_mode unshaded;
void fragment(){
	vec3 m = texture(TEXTURE, UV).rgb;
	vec3 ink = mix(vec3(.51,.46,.34),vec3(.82,.73,.54),m.r);
	ink=mix(ink,vec3(.19,.235,.21),smoothstep(.1,.42,m.g));
	ink=mix(ink,vec3(1.,.91,.68),m.b*.97);
	COLOR=vec4(ink,.96*smoothstep(.0,.10,m.r));
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = wash
	_ward.material = mat
	for part: Control in [_roads,_ward]:
		_surface.add_child(part)
		part.mouse_filter=MOUSE_FILTER_IGNORE
	for layer: Control in [_lens,_marks,_arrow]:
		layer.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(layer)
		layer.size = size
	_marks.draw.connect(_draw_marks)
	_arrow.draw.connect(_draw_arrow)


func _orient(yaw: float) -> void:
	_yaw = wrapf(yaw,-PI,PI)
	_film.set_shader_parameter("heading",Vector2(cos(_yaw),sin(_yaw)))
	_marks.queue_redraw()
	if _party.length()>6 or not _title.is_empty():
		_arrow.queue_redraw()


func _process(delta: float) -> void:
	var gap := angle_difference(_yaw,_wanted_yaw)
	if absf(gap)<.0000001:
		return
	# 按真实帧间隔走最短弧。慢转每帧仍有变化，停下后贴准最后一帧。
	_orient(_wanted_yaw if absf(gap)<.00001 else _yaw+gap*(1.0-exp(-delta/.026)))


func follow(pos: Vector2, yaw: float, immediate := false) -> void:
	_wanted_yaw = wrapf(yaw,-PI,PI)
	if (immediate or Ink.reduced_motion or not is_visible_in_tree()) and _yaw!=_wanted_yaw:
		_orient(_wanted_yaw)
	if _eye!=pos:
		_eye = pos
		_film.set_shader_parameter("scroll",(_eye-_origin)*_ppm)
		_marks.queue_redraw()
		if _party.length()>6 or not _title.is_empty():
			_arrow.queue_redraw()


func update_view(ground: Node3D, pos: Vector2, yaw: float, moved: bool, immediate := true) -> void:
	follow(pos,yaw,immediate or _ground!=ground)
	if ground == null:
		return
	var seq := int(ground.get("build_seq")) if "build_seq" in ground else 0
	if moved or seq != _scene or ground != _ground:
		if seq != _scene or ground != _ground:
			_sample_center = Vector2.INF
		_ground = ground
		_scene = seq
		_origin = pos
		_local = pos-Vector2(ground.global_position.x,ground.global_position.z)
		_ward_view()
		# 方格以世界坐标为基准，每格 300 米，随地形转动和移动。
		_film.set_shader_parameter("grid_step",0.0 if local_view else 300.0*_ppm)
		_film.set_shader_parameter("grid_origin",_origin.posmod(300.0)*_ppm)
		if not local_view: _shade()
		_project_roads()
		_nearby_marks()
		_marks.queue_redraw()
		_surface.queue_redraw()
		_stamp.render_target_update_mode = SubViewport.UPDATE_ONCE
		_film.set_shader_parameter("scroll",Vector2.ZERO)


func _ward_view() -> void:
	var ward: Dictionary = street.place if is_instance_valid(street) else {}
	var near := false
	if ward.get("paving")!=null:
		var c := Vector2(ward.center.x,ward.center.z)
		near = (_origin-c).length()<minf(float(ward.street_extent)+55,210)
		if near:
			if _street_id!=str(ward.id) or _ward.texture==null:
				_street_id=ward.id
				_ward.texture=ImageTexture.create_from_image(ward.paving)
			_ward.size=Vector2.ONE*float(ward.street_extent)*2.0*(SCALE/110)
			_ward.position=PIVOT+(c-_origin)*(SCALE/110)-_ward.size*.5
			_services = street.directory()
	if local_view!=near:
		local_view=near
		_span=110.0 if near else 1200.0
		_ppm=SCALE/_span
		_pitch=_reach()*2/GRID
		_sample_center=Vector2.INF
	_ward.visible=near
	if not near:
		_services.clear()
		_ward.texture=null
		_street_id=""

func roads_changed(ground: Node3D) -> bool:
	return ground != null and "_mask_tex" in ground and _roads.texture != ground.get("_mask_tex")


func _shade() -> void:
	# 多留一圈可滑动的边和一圈用于求坡度的样本。走过一个网格才重采样。
	var anchor := (_local/_pitch).round()*_pitch
	if anchor == _sample_center:
		return
	_sample_center = anchor
	var heights := PackedFloat32Array()
	var tones := PackedColorArray()
	var n := GRID+4
	heights.resize(n*n)
	tones.resize(n*n)
	for y in n:
		for x in n:
			var p := anchor + (Vector2(x,y)-Vector2.ONE*(n-1)*.5)*_pitch
			var ll: Vector2 = _ground.lonlat_of(p.x,p.y)
			var h := TG.base_height(ll.x,ll.y)
			var i := x+n*y
			heights[i] = h
			tones[i] = TG.landform_color(TG.landform_kind(ll.x,ll.y,h))
	var img := Image.create(GRID+2,GRID+2,false,Image.FORMAT_RGB8)
	for y in GRID+2:
		for x in GRID+2:
			var i := x+1+(y+1)*n
			var slope := (heights[i+1]-heights[i-1]+heights[i+n]-heights[i-n])/(4*_pitch)
			var light := clampf(.5+slope*1.8,.04,.96)
			var col := Color("34473e").lerp(Color("fae2ad"),light).lerp(tones[i],.065)
			if heights[i] < -8.0:
				col = Color("305560")
			img.set_pixel(x,y,col)
	if _base == null:
		_base = ImageTexture.create_from_image(img)
	else:
		_base.update(img)


func _project_roads() -> void:
	# 直接复用城建生成的单通道路网，不将整张遮罩从显卡读回。
	_roads.texture = _ground.get("_mask_tex") as Texture2D if "_mask_tex" in _ground else null
	if not _roads.texture:
		_roads.hide()
		return
	var box: Vector4 = _ground.get("_mask_rect")
	var half := Vector2(box.z,box.w)
	_roads.position = PIVOT+(Vector2(box.x,box.y)-_local-half)*_ppm
	_roads.size = half*2*_ppm
	_roads.visible = not local_view and VIEW.intersects(_roads.get_rect())
	if _roads.material == null:
		var shade := Shader.new()
		shade.code = """
shader_type canvas_item;
render_mode unshaded;
void fragment() {
	vec2 d = fwidth(UV)*0.24;
	float m = texture(TEXTURE, UV+vec2(d.x,d.y)).r + texture(TEXTURE, UV-vec2(d.x,d.y)).r
	        + texture(TEXTURE, UV+vec2(d.x,-d.y)).r + texture(TEXTURE, UV+vec2(-d.x,d.y)).r;
	COLOR = vec4(.205,.155,.105,COLOR.a*min(1.,m*.48));
}
"""
		var paper := ShaderMaterial.new()
		paper.shader = shade
		_roads.material = paper


func _draw_surface() -> void:
	_surface.draw_rect(VIEW,Color("998b69"))
	if local_view or _base == null:
		return
	var uv := Vector2.ONE+(_local-_sample_center)/_pitch
	_surface.draw_texture_rect_region(_base,VIEW,Rect2(uv,Vector2.ONE*GRID))
	_draw_rivers()
	_draw_streets()


func _draw_rivers() -> void:
	var ll: Vector2 = _ground.lonlat_of(_local.x,_local.y)
	# 地形在建区时已装载河网，这里只查附近的分桶。
	var half := Vector2(_reach()/(111320*maxf(.01,cos(deg_to_rad(ll.y)))),_reach()/110540)
	for segment in TG.RiverSurface.nearby_segments(ll,half):
		var a: Vector2 = _ground.world_xz(segment[0],segment[1])
		var b: Vector2 = _ground.world_xz(segment[2],segment[3])
		var width := maxf(1.7,2.0*float(segment[4])*_ppm)
		a = PIVOT + (a-_origin)*_ppm
		b = PIVOT + (b-_origin)*_ppm
		if not VIEW.intersects(Rect2(a,b-a).abs().grow(width)):
			continue
		_surface.draw_line(a,b,Color("264f55"),width+1.6,true)
		_surface.draw_line(a,b,Color("699fa0"),width,true)


func _draw_streets() -> void:
	# 普通城市用地表材质已有的环道和主路参数。有独立路网的城市只画其遮罩。
	var ground_mat := _ground.get("_mat_cache") as ShaderMaterial if "_mat_cache" in _ground else null
	if not ground_mat:
		return
	var cities: Variant = ground_mat.get_shader_parameter("road_city_a")
	var rings: Variant = ground_mat.get_shader_parameter("road_city_b")
	if cities == null or rings == null:
		return
	for i in mini(cities.size(),rings.size()):
		var city: Vector4 = cities[i]
		if city.z <= 0:
			continue
		var p := PIVOT+(Vector2(city.x,city.y)-_local)*_ppm
		var radius := city.z*_ppm
		var box := Rect2(p-Vector2.ONE*radius,Vector2.ONE*radius*2)
		if not VIEW.intersects(box):
			continue
		_surface.draw_rect(box,Color("433d2b65"))
		_surface.draw_rect(box,Color("282e24e0"),false,2.8,true)
		_surface.draw_rect(box,Color("d9bb7bbf"),false,1,true)
		if _roads.visible and _roads.get_rect().get_center().distance_to(p)<1:
			continue
		var ring: Vector4 = rings[i]
		var r := ring.x*_ppm
		var tint := Color("503d2be8")
		_surface.draw_rect(Rect2(p-Vector2.ONE*r,Vector2.ONE*r*2),tint,false,maxf(1.1,ring.y*_ppm),true)
		for axis: Vector2 in [Vector2.RIGHT,Vector2.DOWN]:
			var delta := axis*(radius+ring.z*_ppm)
			_surface.draw_line(p-delta,p+delta,tint,maxf(1.35,city.w*_ppm),true)


func _inside(at: Vector2, cut:=.82) -> bool:
	return ((at-CENTER)/RADII).length()<cut and at.distance_to(CENTER)>19

# 经纬度、城门和聚落只在更新底图时转换。转向只投影已筛出的附近点。
func _nearby_marks() -> void:
	_cities.clear()
	_gates.clear()
	if local_view:
		return
	for city in TG.cities():
		var world: Vector2 = _ground.world_xz(float(city.lon),float(city.lat))
		if world.distance_to(_origin)<_span*2.0+14.0:
			_cities.append(world)
	for town: Dictionary in Town.platforms:
		var center: Vector2 = _ground.world_xz(float(town.lon),float(town.lat))
		var half := float(town.half)
		if center.distance_to(_origin)>half*1.42+_reach()+14.0:
			continue
		var gates := 4 if half>=1200. else int(Kit.kit_of(str(town.faction)).gates)
		var sides := [Vector2.DOWN,Vector2.UP,Vector2.LEFT,Vector2.RIGHT]
		for i in mini(gates,4):
			_gates.append(center+sides[i]*half)


func _draw_marks() -> void:
	var c := _marks
	var pin := goal + (last_route_update-_eye) if not _title.is_empty() else Vector2.ZERO
	if _ground and not local_view:
		for w in _cities:
			var offset := w-_eye
			var at := project_offset(offset,.74)
			if not _inside(at) or (not _title.is_empty() and at.distance_to(project_offset(pin,.695)) < 20):
				continue
			var fade := (1.0-smoothstep(_span*1.6,_span*2.0,offset.length()))*maxf(.84,_opacity(at))
			_city_seal(c,at,fade)
		# 颜色与墙体拉开，图记只落在实际有门洞的墙面。
		for gate in _gates:
			var at := project_offset(gate-_eye)
			if not _inside(at):continue
			var a := _opacity(at)
			var ink := Color(Color("f4d7a4"),a)
			c.draw_circle(at,6.6,Color(Color("3a261a"),a),true,-1,true)
			c.draw_polyline(PackedVector2Array([at+Vector2(-4,-1),at+Vector2(0,-3.7),at+Vector2(4,-1)]),ink,1.6,true)
			c.draw_rect(Rect2(at-Vector2(2.6,1),Vector2(5.2,4.2)),ink,false,1.3,true)
		if "_pal_rect" in _ground:
			var palace: Vector4 = _ground.get("_pal_rect")
			if palace.z>0 and palace.w>0:
				var middle := Vector2(palace.x,palace.y)-_local-(_eye-_origin)
				var pt := project_offset(middle)
				if _inside(pt): _service(c,pt,"宫",false)
	elif local_view:
		var used: Array[Vector2] = []
		for priority in [true,false]:
			for item in _services:
				var tracked: bool = street.tracking==item.key
				if priority!=tracked:continue
				var at := project_offset(Vector2(item.at.x,item.at.z)-_eye,.69 if tracked else 1.)
				if not _inside(at) or (not _title.is_empty() and at.distance_to(project_offset(pin,.695))<18):continue
				var density := 1.0
				for point in used:
					density = minf(density,smoothstep(18.,25.,point.distance_to(at)))
				if density<=0.0:continue
				used.append(at)
				var tag: String = "募" if item.has("tier") else str(item.title).left(1)
				if item.get("page")=="forge":tag="铁"
				_service(c,at,tag,tracked,density)

func _city_seal(c: Control, p: Vector2, alpha: float) -> void:
	var gold := Color(Color("ffe3a6"),alpha)
	var red := Color(Color("a53320"),alpha)
	var box := Rect2(p-Vector2(9,8),Vector2(18,16))
	c.draw_rect(box.grow(1.5),Color(Field.NIGHT,alpha*.8))
	c.draw_rect(box,red)
	c.draw_rect(box,gold,false,1.,true)
	var roof := PackedVector2Array([p+Vector2(-6,-1),p+Vector2(0,-5),p+Vector2(6,-1)])
	c.draw_polyline(roof,gold,1.5,true)
	c.draw_line(p+Vector2(-6,0),p+Vector2(6,0),gold,1.2,true)
	for side in [-1,1]:
		c.draw_line(p+Vector2(side*4,0),p+Vector2(side*4,5),gold,1.6,true)


func _opacity(p: Vector2) -> float:
	return 1.-smoothstep(.55,.83,((p-CENTER)/RADII).length())

func _service(c: Control, p: Vector2, tag: String, tracked: bool, density := 1.0) -> void:
	var alpha := 1.0 if tracked else _opacity(p)*density*smoothstep(19.,27.,p.distance_to(CENTER))
	c.draw_circle(p,9.0,Ink.SEAL if tracked else Color(Color("102322"),alpha),true,-1,true)
	c.draw_arc(p,9.0,0,TAU,28,Color(Ink.GOLD,alpha*.84),1.,true)
	Ink.text(c,tag,p-Vector2(9,0),13,Ink.PAPER if tracked else Color(Color("f3dca9"),alpha),"serif",HORIZONTAL_ALIGNMENT_CENTER,18)

func _draw_arrow() -> void:
	var c := _arrow
	var cone := PackedVector2Array([CENTER])
	var colors := PackedColorArray([Color("fff1ba80")])
	for i in 19:
		cone.append(CENTER+Vector2.UP.rotated(lerpf(-.60,.60,i/18.0))*72)
		colors.append(Color("fff1af00"))
	c.draw_polygon(cone,colors)
	var delta := last_route_update-_eye if last_route_update.is_finite() else Vector2.ZERO
	if _party.length()>6:
		_target(c,_party+delta,Color("afd3c8"),false)
	if not _title.is_empty() and goal.length()>2:
		_target(c,goal+delta,Color("ffdd93"),true)
	var points := PackedVector2Array([CENTER+Vector2(0,-12),CENTER+Vector2(7,8),CENTER+Vector2(0,4),CENTER+Vector2(-7,8)])
	c.draw_colored_polygon(points,Color("c44327"))
	points.append(points[0])
	c.draw_polyline(points,Color("33221b"),3.6,true)
	c.draw_polyline(points,Color("fff1c6"),1.45,true)

func _target(c: Control, offset: Vector2, tone: Color, route: bool) -> void:
	var tip := project_offset(offset,.695)
	var axis := (tip-CENTER).normalized()
	if tip.distance_to(CENTER)<10:return
	if route and tip.distance_to(CENTER)>21:
		c.draw_dashed_line(CENTER+axis*15,tip,Color("59311ed8"),2.8,4)
		c.draw_dashed_line(CENTER+axis*15,tip,Color("ffdc95"),1.4,4)
	Ink.diamond(c,tip,7.,Field.NIGHT)
	Ink.diamond(c,tip,5.5,tone)
	Ink.diamond(c,tip,3.1,Ink.SEAL if route else Field.NIGHT)
	if ((tip-CENTER)/RADII).length()>.694:
		c.draw_polyline(PackedVector2Array([tip+axis*4+axis.orthogonal()*5,tip+axis*10,tip+axis*4-axis.orthogonal()*5]),tone,2.,true)
