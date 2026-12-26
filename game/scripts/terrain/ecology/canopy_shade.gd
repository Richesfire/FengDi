extends RefCounted
## 林下的天空遮蔽。工作线程将实际树冠投到二维小图，主线程只更新脏层。
## 两侧共用首尾采样点。邻块进出时重新合入越界的树荫，不修改原始栅格。
const Ecology := preload("res://scripts/terrain/ecology/terrain_ecology.gd")
const SIDE := 512
const EDGE := SIDE - 1
const SCALE := float(EDGE) / Ecology.SIZE
# 两个不相交的视点各有约 12 块近地。预留回落缓冲和长骑时的交接量。
const SLOTS := 48
var _array: Texture2DArray
var _free: Array[int] = []
var _live := {}
var _dirty := {}


func bind(ground: ShaderMaterial) -> void:
	if _array == null:
		var blank := Image.create(SIDE,SIDE,false,Image.FORMAT_R8)
		blank.fill(Color.BLACK)
		blank.generate_mipmaps()
		var images: Array[Image] = []
		for slot in SLOTS:
			images.append(blank)
			_free.append(slot)
		_array = Texture2DArray.new()
		if _array.create_from_images(images) != OK:
			push_warning("无法建立林下遮蔽图，继续使用地貌底色")
			_free.clear()
			return
	ground.set_shader_parameter("canopy_ao",_array)


static func _stamp(data: PackedByteArray, x: float, z: float, radius: float, opacity: float) -> void:
	var inv := 1.0/(radius*radius)
	var first := maxi(0,ceili(x-radius))
	var last := mini(SIDE,floori(x+radius)+1)
	for row in range(maxi(0,ceili(z-radius)),mini(SIDE,floori(z+radius)+1)):
		var dz := 1.0-(row-z)*(row-z)*inv
		var start := row*SIDE
		for col in range(first,last):
			var k := dz-(col-x)*(col-x)*inv
			if k > 0.0:
				var i := start+col
				data[i] += roundi((255-data[i])*opacity*k*k)


static func bake(batches: Dictionary) -> Dictionary:
	var data := PackedByteArray()
	var spill := {}
	for group: Vector2i in batches:
		if group.x >= Ecology.ROCK:
			continue
		if data.is_empty():
			data.resize(SIDE*SIDE)
		var conifer := group.x < 4 or group.x == 15
		for xf: Transform3D in batches[group][0]:
			var x := xf.origin.x*SCALE
			var z := xf.origin.z*SCALE
			var size := xf.basis.x.length()
			# 幼树在四个像素之间也要留一点遮蔽，针叶林的树冠更窄。
			var r := clampf((5.2 if conifer else 7.1)*size*SCALE+0.57,1.35,4.8)
			var a := clampf(size*0.51+0.26,0.36,0.94)
			_stamp(data,x,z,r,a)
			if x>r and z>r and x<EDGE-r and z<EDGE-r:
				continue
			for j in range(-1 if z<r else 0,2 if z>EDGE-r else 1):
				for i in range(-1 if x<r else 0,2 if x>EDGE-r else 1):
					if i==0 and j==0:
						continue
					var offset := Vector2i(i,j)
					if not spill.has(offset):
						spill[offset] = PackedVector4Array()
					spill[offset].append(Vector4(x-i*EDGE,z-j*EDGE,r,a))
	return {"data":data,"spill":spill}


func add_tile(key: Vector2i, tile: MeshInstance3D, shade: Dictionary) -> void:
	if _array == null or shade.is_empty():
		return
	shade.node = tile
	shade.slot = -1
	_live[key] = shade
	_dirty[key] = true
	for offset: Vector2i in shade.spill:
		if _live.has(key+offset):
			_dirty[key+offset] = true


func remove_tile(key: Vector2i) -> void:
	if not _live.has(key):
		return
	var shade: Dictionary = _live[key]
	if shade.slot >= 0:
		_free.append(shade.slot)
	_live.erase(key)
	_dirty.erase(key)
	for offset: Vector2i in shade.spill:
		if _live.has(key+offset):
			_dirty[key+offset] = true


# 限每帧一个纹理层。未绑定的地块继续用默认值 -1，绝不短暂读取上一块的树影。
func flush_one() -> void:
	if _dirty.is_empty():
		return
	for key: Vector2i in _dirty.keys():
		var shade: Dictionary = _live[key]
		if shade.slot < 0 and _free.is_empty():
			continue
		_dirty.erase(key)
		var data: PackedByteArray = shade.data.duplicate()
		for j in range(-1,2):
			for i in range(-1,2):
				var dir := Vector2i(i,j)
				var other := key-dir
				if not _live.has(other) or not _live[other].spill.has(dir):
					continue
				if data.is_empty():
					data.resize(SIDE*SIDE)
				for p: Vector4 in _live[other].spill[dir]:
					_stamp(data,p.x,p.y,p.z,p.w)
		if data.is_empty():
			if shade.slot >= 0:
				shade.node.set_instance_shader_parameter("canopy_layer",-1.0)
				_free.append(shade.slot)
				shade.slot = -1
			continue
		if shade.slot < 0:
			shade.slot = _free.pop_back()
		var image := Image.create_from_data(SIDE,SIDE,false,Image.FORMAT_R8,data)
		image.generate_mipmaps()
		_array.update_layer(image,shade.slot)
		shade.node.set_instance_shader_parameter("canopy_layer",float(shade.slot))
		break
