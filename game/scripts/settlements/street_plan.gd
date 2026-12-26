extends RefCounted
## 每座聚落只在建造时绘制一次地块。所有坐标都是城心向东、向南的米数。
## 屋面范围用于排布，墙身和柱脚用于碰撞。门洞不放整块包围盒。
const GOODS := preload("res://assets/city/street_goods.res")
const Joinery := preload("res://scripts/settlements/town_joinery.gd")
const WALL := "cn_yard_wall"
const FENCE := "cn_fence"
const WARD := "cn_ward_wall"
const TURN := PI * 0.5
const SOLIDS := {
	"street_awning":Vector3.ZERO, "street_indigo":Vector3.ZERO,
	"street_tether":Vector3(2.66,1.2,.74), "street_baskets":Vector3(1.61,.52,1.01),
	"street_jars":Vector3(1.48,.8,1.05), "street_rack":Vector3(2.5,1.48,.66),
	"street_wood":Vector3(1.25,.62,1.28), "street_bales":Vector3(1.25,.84,.78),
	"street_sign":Vector3(.36,3.1,.36),
	"cn_house_a":Vector3(8.0,4.2,6.2), "cn_house_c":Vector3(7.8,6.6,6.3),
	"cn_house_d":Vector3(6.6,3.8,5.5), "cn_house_e":Vector3(5.1,3.3,4.8),
	"cn_inn":Vector3(10.6,7.6,9.2), "cn_wine_house":Vector3(8.7,5.5,7.5),
	"cn_shop":Vector3(6.8,4.1,5.8), "cn_stall":Vector3(3.6,1.5,2.8),
	"cn_stable":Vector3(5.9,2.9,3.95), "cn_workshop":Vector3(6.7,4.2,5.8),
	"cn_post":Vector3(10.1,3.75,6.9), "cn_market":Vector3(11.2,2.6,5.6),
	"cn_well":Vector3(2.25,1.1,2.2), "cn_well_pavilion":Vector3(2.45,1.1,2.4),
	"cn_lantern":Vector3(.32,3.2,.32), "cn_wine_flag":Vector3(.28,4.2,.28),
	"cn_tree_city_huai":Vector3(.51,3.1,.51), "cn_tree_city_liu":Vector3(.56,3.2,.56),
	"cn_tree_small":Vector3(.32,2.5,.32), "cn_stele":Vector3(.85,1.9,.4),
	"cn_hall":Vector3(11.7,5.2,7.7), "cn_shrine":Vector3(4.8,3.8,5.8),
	"cn_granary":Vector3(8.9,5.4,5.2), "cn_granary_l":Vector3(13.8,6.2,9.4),
	"cn_yamen":Vector3(23.5,6.5,12.7), "cn_yamen_s":Vector3(19.9,6.0,10.2),
	"cn_temple":Vector3(10.3,5.2,9.2), "cn_school":Vector3(18.5,7.0,12.5),
	"cn_armory":Vector3(18.3,5.0,11.4), "cn_barracks":Vector3(22.0,4.3,7.7),
	"cn_watch_tower":Vector3(6.8,12.5,6.8), "cn_drum_tower":Vector3(10.3,14.0,10.3),
	"cn_ward_gate":Vector3.ZERO, "cn_yard_gate":Vector3.ZERO, "cn_paifang":Vector3.ZERO,
	"cn_market_gate":Vector3.ZERO, "cn_corridor":Vector3.ZERO, "cn_drain":Vector3.ZERO,
}
const SOIL := 0.29
const SQUARE := 0.46
const PATH := 0.68
const HIGHWAY := 1.0

class Piece:
	var key: String
	var at: Vector2
	var yaw: float
	var scale_x: float
	var size: Vector3

	func _init(id: String, point: Vector2, angle: float, width: float, solid: Vector3) -> void:
		key = id
		at = point
		yaw = angle
		scale_x = width
		size = solid

	func footprint() -> Vector2:
		var across := absf(sin(yaw))
		var along := absf(cos(yaw))
		return Vector2(size.x * along + size.z * across, size.z * along + size.x * across)

var parts: Array[Piece] = []
var courts: Array[Rect2] = []
var squares: Array[Rect2] = []
var lanes: Array[Rect2] = []
var streets: Array[Rect2] = []
var shops: Array[Dictionary] = []
var gates: Array[Dictionary] = []
var extent: float
var seed_id: int


func _init(radius: float, city_id: String) -> void:
	extent = radius
	seed_id = hash(city_id)


static func goods(key: String) -> Mesh:
	var index := GOODS.find_item_by_name(key)
	return GOODS.get_item_mesh(index) if index >= 0 else null


func canopy(id: String, x: float, z: float, yaw: float) -> void:
	prop(id,x,z,yaw)
	for side: float in [-1.,1.]:
		var at := Vector2(x,z)+Vector2(cos(yaw),-sin(yaw))*side*2.32
		parts.append(Piece.new("",at+Vector2(sin(yaw),cos(yaw))*1.14,yaw,1.,Vector3(.18,2.45,.18)))


func prop(id: String, x: float, z: float, yaw := 0.0) -> void:
	parts.append(Piece.new(id, Vector2(x,z), yaw, 1., SOLIDS[id]))


## 墙段的末端落在给定端点上。城市用整段碰撞，坡上的县治按每节台基取高。
func wall(ax: float, az: float, bx: float, bz: float, id := WALL) -> void:
	var start := Vector2(ax,az)
	var delta := Vector2(bx,bz) - start
	var length := delta.length()
	if length < .1:
		return
	var unit := 4.0 if id == FENCE else 6.0
	var count := maxi(1, roundi(length / unit))
	var yaw := -atan2(delta.y, delta.x)
	var span := length / count
	var size := Vector3(span, 2.38, .42)
	if id == FENCE:
		size = Vector3(span, 1.28, .19)
	elif id == WARD:
		size = Vector3(span, 3.12, .81)
	if extent >= 100.:
		parts.append(Piece.new("", start+delta*.5, yaw, 1., Vector3(length,size.y,size.z)))
		size = Vector3.ZERO
	for k in count:
		parts.append(Piece.new(id, start + delta * ((k + .5) / count), yaw, span / unit, size))


func entrance(id: String, x: float, z: float, yaw: float) -> void:
	prop(id,x,z,yaw)
	var offset := 1.6
	var width := .45
	if id == "cn_ward_gate":
		offset = 3.05
		width = 1.6
	elif id == "cn_paifang":
		offset = 2.37
	elif id == "cn_market_gate":
		offset = 4.75
		width = 1.9
	for side: float in [-1.,1.]:
		var post := Vector2(x,z) + Vector2(cos(yaw),-sin(yaw)) * offset * side
		parts.append(Piece.new("", post, yaw, 1., Vector3(width,3.8,width)))


func pave(x: float, z: float, w: float, d: float, surface := SOIL) -> void:
	var rect := Rect2(x-w*.5,z-d*.5,w,d)
	if surface == HIGHWAY:
		streets.append(rect)
	elif surface == PATH:
		lanes.append(rect)
	elif surface == SQUARE:
		squares.append(rect)
	else:
		courts.append(rect)


## 只由靠近的聚落上传这一张图。RGB 为夯土、墙脚和道路，A 存落地的灯影。
func paving() -> Image:
	var resolution := 512 if extent<100. else (1024 if extent<500. else 2048)
	var im := Image.create_empty(resolution,resolution,false,Image.FORMAT_RGBA8)
	var pixels := resolution / (2.0 * extent)
	for area in [[courts,Color(.62,0,0)],[squares,Color(.88,0,0)],
			[lanes,Color(.85,0,.52)],[streets,Color(.92,0,1.)]]:
		for box: Rect2 in area[0]:
			_stamp(im,box,pixels,area[1])
	var lights: Array[Vector2] = []
	for part in parts:
		if part.key=="cn_lantern":
			lights.append(part.at)
		elif part.key in Joinery.LIGHTS:
			var spot: Vector3 = Joinery.LIGHTS[part.key]
			for side: float in [-1.,1.]:
				lights.append(part.at+Vector2(spot.x*side,spot.z).rotated(-part.yaw))
		# 大城院墙在规划里有一根整段碰撞，避开逐块描边。角门两边仍保留车马通道。
		if part.key.begins_with("cn_tree"):
			_tree_shadow(im,(part.at+Vector2.ONE*extent)*pixels,pixels)
		if part.size.x>=2. and part.size.z>0. and part.size.z<1. and (part.key=="" or part.key in [WALL,WARD,FENCE]):
			var span := part.footprint()
			_stamp(im,Rect2(part.at-span*.5,span).grow(.48),pixels,Color(.48,.64,0))
		if part.size.x < 2.0 or part.size.z < 2.0:
			continue
		var size := part.footprint()
		var box := Rect2(part.at - size * .5, size)
		_stamp(im,box.grow(.75),pixels,Color(.69,.47,0))
		_stamp(im,box.grow(.25),pixels,Color(.69,1,0))
	# 最后写 A，门前的铺地、树荫不会抹掉灯影。灯光强度由日照统一调节。
	for at in lights:
		_lamp(im,(at+Vector2.ONE*extent)*pixels,pixels)
	im.generate_mipmaps()
	return im


func _stamp(im: Image, rect: Rect2, scale: float, ink: Color) -> void:
	var a := Vector2i(((rect.position + Vector2.ONE * extent) * scale).round())
	var b := Vector2i(((rect.end + Vector2.ONE * extent) * scale).round())
	var box := Rect2i(a, b-a).intersection(Rect2i(Vector2i.ZERO,im.get_size()))
	if box.has_area():
		ink.a = 0.
		im.fill_rect(box,ink)


## 宫城、御道在里坊之后排定，树和灯直接沿用已落位的实例坐标，不另算一遍布点。
static func landmarks(im: Image, center: Vector2, radius: float, instances: Dictionary) -> void:
	var pixels := im.get_width()/(2.*radius)
	var origin := Vector2.ONE*radius-center
	for key: String in ["cn_tree_city_huai","cn_tree_city_liu","cn_lantern"]:
		for pose: Transform3D in instances.get(key,[]):
			var at := Vector2(pose.origin.x,pose.origin.z)+origin
			# 坊内树、灯已烘过。只补御街、宫院和两市的专门构件。
			var p := at-Vector2.ONE*radius
			if absf(p.x)>30. and not (p.y< -118. and absf(p.x)<322.) and not (absf(absf(p.x)-750.)<128. and absf(p.y-150.)<128.):
				continue
			if key=="cn_lantern":
				_lamp(im,at*pixels,pixels)
			else:
				_tree_shadow(im,at*pixels,pixels)
	im.generate_mipmaps()


static func _tree_shadow(im: Image, center: Vector2, pixels: float) -> void:
	_falloff(im,center,pixels*2.85,false)


static func _lamp(im: Image, center: Vector2, pixels: float) -> void:
	_falloff(im,center,pixels*5.2,true)


static func _falloff(im: Image, center: Vector2, radius: float, lamp: bool) -> void:
	var limit := im.get_width()
	var low := Vector2i((center-Vector2.ONE*radius).floor()).maxi(0)
	var high := Vector2i((center+Vector2.ONE*radius).ceil()).mini(limit)
	for y in range(low.y,high.y):
		for x in range(low.x,high.x):
			var relative := Vector2(x+.5,y+.5).distance_squared_to(center)/(radius*radius)
			if relative<1.:
				var ink := im.get_pixel(x,y)
				if lamp:
					# 留出 1.0 给旧 RGB 贴图默认的无效 A 通道。
					ink.a = maxf(ink.a,.92*(1.-relative)*(1.-relative)/(1.+4.1*relative))
				else:
					ink.g = maxf(ink.g,.90*(1.-relative)*(1.-relative))
				im.set_pixel(x,y,ink)
