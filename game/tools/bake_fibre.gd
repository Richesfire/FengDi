extends SceneTree
## 离线生成可重复的线性标量图。R 短毛、G 鬃丝、B 毛束、A 麻纱。
## godot --headless --path game --script res://tools/bake_fibre.gd
const SIZE := 512
const TARGET := "res://assets/actors/fibre.res"
var _rng := RandomNumberGenerator.new()


func _strokes(data: PackedByteArray, channel: int, count: int, span: float, tilt: float, width: float) -> void:
	var field := PackedFloat32Array()
	field.resize(SIZE*SIZE)
	for strand in count:
		var x := _rng.randi_range(0,SIZE-1)
		var y := _rng.randf_range(0.,SIZE)
		var length := roundi(span*_rng.randf_range(.45,1.63))
		var dy := _rng.randfn(0.,tilt)
		var bend := _rng.randfn(0.,.027)*length
		var strength := _rng.randfn(0.,1.)
		for i in length:
			var t := float(i)/length
			var w := sin(PI*t)
			var axis := y+i*dy+bend*w
			var radius := width*(1.-.42*t)
			for j in range(floori(axis-width),ceili(axis+width)+1):
				var value := maxf(.0,1.-absf(axis-j)/radius)
				field[(j & 511)*SIZE+((i+x) & 511)] += value*strength*w
	var sum := 0.
	for v in field:
		sum += v*v
	var amp := 46./sqrt(sum/field.size())
	for i in field.size():
		data[i*4+channel] = clampi(roundi(128.+field[i]*amp),0,255)


func _initialize() -> void:
	_rng.seed = 209
	var data := PackedByteArray()
	data.resize(SIZE*SIZE*4)
	_strokes(data,0,54800,16.,.105,1.42)
	_strokes(data,1,9200,109.,.034,1.56)
	_strokes(data,2,5180,41.,.085,5.27)
	_strokes(data,3,21470,22.,.028,2.24)
	var img := Image.create_from_data(SIZE,SIZE,false,Image.FORMAT_RGBA8,data)
	img.generate_mipmaps()
	var err := ResourceSaver.save(ImageTexture.create_from_image(img),TARGET,ResourceSaver.FLAG_COMPRESS)
	if err!=OK:
		push_error("纤维纹理写入失败 %s" % error_string(err))
	quit(int(err!=OK))
