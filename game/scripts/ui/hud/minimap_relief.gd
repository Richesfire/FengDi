extends RefCounted
## 野外小地图的滑动地形图。多留一圈供平移，再多一圈高程用于求坡度。
## 内存只容纳当前窗口。按地面格号循环寻址，走一格只补一条边。
const TG := preload("res://scripts/terrain/terrain_gen.gd")
const GRID := 68
const PIXELS := GRID+2
const SAMPLES := PIXELS+2
const CENTER := Vector2.ONE*((SAMPLES-1)*.5)
const DARK := Color("34473e")
const LIGHT := Color("fae2ad")
const WATER := Color("305560")
var _heights := PackedFloat32Array()
var _tones := PackedColorArray()
var _cell := Vector2i.ZERO
var image: Image
var last_samples := 0


func _init() -> void:
	_heights.resize(SAMPLES*SAMPLES)
	_tones.resize(SAMPLES*SAMPLES)


## 新旧正方形的差集最多两条矩形，不重复处理斜移时的角。
static func _edges(side: int, kept: Rect2i) -> Array[Rect2i]:
	if not kept.has_area():
		return [Rect2i(0,0,side,side)]
	var strips: Array[Rect2i] = []
	if kept.size.x < side:
		var x := 0 if kept.position.x>0 else kept.end.x
		strips.append(Rect2i(x,0,side-kept.size.x,side))
	if kept.size.y < side:
		var y := 0 if kept.position.y>0 else kept.end.y
		strips.append(Rect2i(kept.position.x,y,kept.size.x,side-kept.size.y))
	return strips


static func _overlap(side: int, shift: Vector2i) -> Rect2i:
	var size := Vector2i.ONE*side
	return Rect2i(Vector2i.ZERO,size).intersection(Rect2i(shift,size))


func build(ground: Node3D, cell: Vector2i, pitch: float, reset: bool) -> Image:
	var shift := _cell-cell
	if reset or image==null:
		shift = Vector2i(SAMPLES,0)
	_cell = cell
	last_samples = 0
	if shift==Vector2i.ZERO:
		return image
	for rect: Rect2i in _edges(SAMPLES,_overlap(SAMPLES,shift)):
		last_samples += rect.get_area()
		for y in range(rect.position.y,rect.end.y):
			var row := posmod(cell.y+y,SAMPLES)*SAMPLES
			for x in range(rect.position.x,rect.end.x):
				# 同一格的投影与访问方向无关，避免多次浮点累加造成色块漂移。
				var p := (Vector2(cell+Vector2i(x,y))-CENTER)*pitch
				var ll: Vector2 = ground.lonlat_of(p.x,p.y)
				var h := TG.base_height(ll.x,ll.y)
				var i := row+posmod(cell.x+x,SAMPLES)
				_heights[i] = h
				_tones[i] = TG.landform_color(TG.landform_kind(ll.x,ll.y,h))
	var kept := _overlap(PIXELS,shift)
	var next := Image.create(PIXELS,PIXELS,false,Image.FORMAT_RGB8)
	if kept.has_area():
		next.blit_rect(image,Rect2i(kept.position-shift,kept.size),kept.position)
	for rect: Rect2i in _edges(PIXELS,kept):
		for y in range(rect.position.y,rect.end.y):
			var row := posmod(cell.y+y+1,SAMPLES)*SAMPLES
			var north := posmod(cell.y+y,SAMPLES)*SAMPLES
			var south := posmod(cell.y+y+2,SAMPLES)*SAMPLES
			for x in range(rect.position.x,rect.end.x):
				var col := posmod(cell.x+x+1,SAMPLES)
				var i := row+col
				if _heights[i] < -8.0:
					next.set_pixel(x,y,WATER)
					continue
				var dx := _heights[row+posmod(col+1,SAMPLES)]-_heights[row+posmod(col-1,SAMPLES)]
				var dz := _heights[south+col]-_heights[north+col]
				var slope := (dx+dz)/(4*pitch)
				var light := clampf(.5+slope*1.8,.04,.96)
				next.set_pixel(x,y,DARK.lerp(LIGHT,light).lerp(_tones[i],.065))
	image = next
	return image
