extends Control
## 北朝上。地貌、街道和河道共用世界坐标，只有朝向层随镜头转动。
const TG := preload("res://scripts/terrain/terrain_gen.gd")
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Field := preload("res://scripts/ui/common/field_ink.gd")
const CENTER := Vector2(98,98)
const SPAN := 1200.0
const PPM := 92.0 / SPAN
const GRID := 32
const VIEW := Rect2(6,6,184,184)
const PITCH := SPAN*2/GRID
var _base: ImageTexture
var _sample_center := Vector2.INF
var _roads := TextureRect.new()
var _marks := Control.new()
var _arrow := Control.new()
var _ground: Node3D
var _origin := Vector2.ZERO
var _yaw := 0.0
var _local := Vector2.ZERO
var _scene := -1


func _ready() -> void:
	size = CENTER*2
	mouse_filter = MOUSE_FILTER_IGNORE
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_roads.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_roads.stretch_mode = TextureRect.STRETCH_SCALE
	_roads.hide()
	for layer: Control in [_roads,_marks,_arrow]:
		layer.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(layer)
		layer.size = size
	_marks.draw.connect(_draw_marks)
	_arrow.draw.connect(_draw_arrow)


func update_view(ground: Node3D, pos: Vector2, yaw: float, moved: bool) -> void:
	_yaw = yaw
	_arrow.queue_redraw()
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
		_shade()
		_project_roads()
		queue_redraw()
		_marks.queue_redraw()


func roads_changed(ground: Node3D) -> bool:
	return ground != null and "_mask_tex" in ground and _roads.texture != ground.get("_mask_tex")


func _shade() -> void:
	# 多留一圈可滑动的边和一圈用于求坡度的样本。走过一个网格才重采样。
	var anchor := (_local/PITCH).round()*PITCH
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
			var p := anchor + (Vector2(x,y)-Vector2.ONE*(n-1)*.5)*PITCH
			var ll: Vector2 = _ground.lonlat_of(p.x,p.y)
			var h := TG.base_height(ll.x,ll.y)
			var i := x+n*y
			heights[i] = h
			tones[i] = TG.landform_color(TG.landform_kind(ll.x,ll.y,h))
	var img := Image.create(GRID+2,GRID+2,false,Image.FORMAT_RGB8)
	for y in GRID+2:
		for x in GRID+2:
			var i := x+1+(y+1)*n
			var slope := (heights[i+1]-heights[i-1]+heights[i+n]-heights[i-n])/(4*PITCH)
			var light := clampf(.5+slope*1.8,.04,.96)
			var col := Color("203832").lerp(Color("8e9876"),light).lerp(tones[i],.19)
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
	_roads.position = CENTER+(Vector2(box.x,box.y)-_local-half)*PPM
	_roads.size = half*2*PPM
	_roads.visible = VIEW.intersects(_roads.get_rect())
	if _roads.material == null:
		var shade := Shader.new()
		shade.code = """
shader_type canvas_item;
render_mode unshaded;
void fragment() {
	vec2 d = fwidth(UV)*0.24;
	float m = texture(TEXTURE, UV+vec2(d.x,d.y)).r + texture(TEXTURE, UV-vec2(d.x,d.y)).r
	        + texture(TEXTURE, UV+vec2(d.x,-d.y)).r + texture(TEXTURE, UV+vec2(-d.x,d.y)).r;
	COLOR = vec4(0.96,0.83,0.59,COLOR.a*0.66*m*0.25);
}
"""
		var paper := ShaderMaterial.new()
		paper.shader = shade
		_roads.material = paper


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),Field.NIGHT)
	if _base == null:
		return
	var uv := Vector2.ONE+(_local-_sample_center)/PITCH
	draw_texture_rect_region(_base,VIEW,Rect2(uv,Vector2.ONE*GRID))
	for i in range(-2,3):
		var d := i*500*PPM
		draw_line(CENTER+Vector2(d,-92),CENTER+Vector2(d,92),Color("ecd9ae22"),1)
		draw_line(CENTER+Vector2(-92,d),CENTER+Vector2(92,d),Color("ecd9ae22"),1)
	_draw_rivers()
	_draw_streets()


func _draw_rivers() -> void:
	var ll: Vector2 = _ground.lonlat_of(_local.x,_local.y)
	# 地形在建区时已装载河网，这里只查附近的分桶。
	var half := Vector2(SPAN/(111320*maxf(.01,cos(deg_to_rad(ll.y)))),SPAN/110540)
	for segment in TG.RiverSurface.nearby_segments(ll,half):
		var a: Vector2 = _ground.world_xz(segment[0],segment[1])
		var b: Vector2 = _ground.world_xz(segment[2],segment[3])
		var width := maxf(1.7,2.0*float(segment[4])*PPM)
		a = CENTER + (a-_origin)*PPM
		b = CENTER + (b-_origin)*PPM
		if not VIEW.intersects(Rect2(a,b-a).abs().grow(width)):
			continue
		draw_line(a,b,Color("264f55"),width+1.6,true)
		draw_line(a,b,Color("80b4b5"),width,true)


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
		var p := CENTER+(Vector2(city.x,city.y)-_local)*PPM
		var radius := city.z*PPM
		var box := Rect2(p-Vector2.ONE*radius,Vector2.ONE*radius*2)
		if not VIEW.intersects(box):
			continue
		draw_rect(box,Color("433d2b65"))
		draw_rect(box,Color("282e24e0"),false,2.8,true)
		draw_rect(box,Color("d9bb7bbf"),false,1,true)
		if _roads.visible and _roads.get_rect().get_center().distance_to(p)<1:
			continue
		var ring: Vector4 = rings[i]
		var r := ring.x*PPM
		var tint := Color("eed5a5cd")
		draw_rect(Rect2(p-Vector2.ONE*r,Vector2.ONE*r*2),tint,false,maxf(1.1,ring.y*PPM),true)
		for axis: Vector2 in [Vector2.RIGHT,Vector2.DOWN]:
			var delta := axis*(radius+ring.z*PPM)
			draw_line(p-delta,p+delta,tint,maxf(1.35,city.w*PPM),true)


func _draw_marks() -> void:
	var c := _marks
	if _ground:
		for city in TG.cities():
			var world: Vector2 = _ground.world_xz(float(city.lon),float(city.lat))
			var offset := (world-_origin)*PPM
			if offset.length()>14 and VIEW.grow(-10).has_point(CENTER+offset):
				Ink.diamond(c,CENTER+offset,5.5,Ink.SEAL)
				Ink.diamond(c,CENTER+offset,5.5,Ink.GOLD,true)
		if "_pal_rect" in _ground:
			var palace: Vector4 = _ground.get("_pal_rect")
			if palace.z>0 and palace.w>0:
				var half := Vector2(palace.z,palace.w)*PPM
				var p := CENTER+(Vector2(palace.x,palace.y)-_local)*PPM
				c.draw_rect(Rect2(p-half,half*2),Color("63372cd6"))
				c.draw_rect(Rect2(p-half,half*2),Color("deb679"),false,1.3)
				if half.x>10 and half.y>10:
					Ink.text(c,"宫",p-Vector2(10,0),14,Ink.PAPER,"script",HORIZONTAL_ALIGNMENT_CENTER,20)
	# 刻度和边饰在路网之上，完整覆盖跨边界的线段。
	Field.fade(c,Rect2(0,0,196,44),Color("0a1916d6"),Color("09131100"),true)
	Field.fade(c,Rect2(0,147,196,49),Color("08100e00"),Color("081310e5"),true)
	c.draw_rect(VIEW.grow(3),Field.NIGHT,false,6)
	c.draw_rect(VIEW.grow(1),Color("aa8b5b"),false,1.2,true)
	for corner: Vector2 in [Vector2(5,5),Vector2(191,5),Vector2(191,191),Vector2(5,191)]:
		var inward := (CENTER-corner).sign()
		c.draw_line(corner,corner+inward*Vector2(19,0),Ink.GOLD,2.3)
		c.draw_line(corner,corner+inward*Vector2(0,19),Ink.GOLD,2.3)
		Ink.diamond(c,corner+inward*5,2.5,Ink.GOLD)
	Ink.text(c,"北",Vector2(83,19),16,Ink.PAPER,"script",HORIZONTAL_ALIGNMENT_CENTER,30)
	Ink.diamond(c,Vector2(98,31),2.6,Ink.GOLD)
	var start := Vector2(18,177)
	var end := start+Vector2(500*PPM,0)
	c.draw_line(start,end,Ink.PAPER,1.3)
	for p: Vector2 in [start,end]:
		c.draw_line(p-Vector2(0,4),p+Vector2(0,1),Ink.PAPER,1.3)
	Ink.text(c,"500 米",Vector2(62,174),12,Ink.PAPER,"body")


func _draw_arrow() -> void:
	var c := _arrow
	var f := Vector2(-sin(_yaw),-cos(_yaw))
	var r := Vector2(-f.y,f.x)
	var cone := PackedVector2Array([CENTER])
	var colors := PackedColorArray([Color("ffe7a99a")])
	for i in 19:
		cone.append(CENTER+f.rotated(lerpf(-.58,.58,i/18.0))*68)
		colors.append(Color("fff1af00"))
	c.draw_polygon(cone,colors)
	var points := PackedVector2Array([CENTER+f*13,CENTER-f*8+r*8,CENTER-f*4,CENTER-f*8-r*8])
	c.draw_colored_polygon(points,Color("ab3826"))
	points.append(points[0])
	c.draw_polyline(points,Color("3d2a1a"),4,true)
	c.draw_polyline(points,Color("ffe5aa"),1.9,true)
