extends RefCounted
## 只在相机附近铺设预制草本。每个经纬小格的落点可独立复算。
## 跨帧推进同一格，细地形未就绪时不在粗地形上抢种。
const TG := preload("res://scripts/terrain/terrain_gen.gd")
const Ecology := preload("res://scripts/terrain/ecology/terrain_ecology.gd")
const PLANTS := preload("res://assets/trees/meadow.res")
const WIND := preload("res://shaders/meadow.gdshader")
const SPRAYS := preload("res://assets/trees/meadow_sprays.png")
enum Form { SWARD, OATS, DRY, FORB, REED }
const ROWS := 3000.0
const NORTH := 110540.0
const DEPTH := NORTH/ROWS
const CANDIDATES := 11
const LIMIT_US := 1250
const REACH := 92.0
# 由远及近。整批远离镜头时，缩短实例缓冲区的可见前缀。
const RANGE_M := [92.0, 62.0, 41.0, 27.0]
const SOFTNESS := [0.86, 1.0, 0.62, 0.45, 0.79]
var _patches := {}
var _pending: Array[Vector2i] = []
var _origin: Vector2
var _east: float
var _mat: ShaderMaterial
var _variant: Array[Mesh] = []
var _silhouette: Array[Mesh] = []
var _last := Vector2.INF
var _retry := 0
var _rng := RandomNumberGenerator.new()
var _key: Vector2i
var _corner: Vector2
var _index := -1
var _width: float
var _humidity: float
var _abundance: float
var _river: Vector3
var _bins := []
var _offset := Vector2.ZERO
var _base_y := 0.0
var _quality := 1


func reset(_terrain: Node3D, origin: Vector2) -> void:
	_clear()
	_origin = origin
	_east = 111320.0*cos(deg_to_rad(origin.y))
	# 图集首次由 Godot 扫描时可能按二维素材导入。补好缩小链再给远草使用。
	if _mat == null:
		_mat = ShaderMaterial.new()
		_mat.shader = WIND
		var image := SPRAYS.get_image()
		if image and not image.has_mipmaps() and not image.is_compressed():
			image.fix_alpha_edges()
			image.generate_mipmaps()
			_mat.set_shader_parameter("sprays",ImageTexture.create_from_image(image))
		else:
			_mat.set_shader_parameter("sprays",SPRAYS)
	if _variant.is_empty():
		_variant.resize(13)
		for id in PLANTS.get_item_list():
			_variant[id] = _clump_mesh(id)
		for id in Form.size():
			_silhouette.append(_clump_mesh(id+8,true))


## 保留原型的阔叶、穗和野花。近处细草由带弧度的单叶和分蘖共同构成，
## 中景只画叶簇，避免投影不足一像素的短草变成黑色的三角噪点。
static func _clump_mesh(id: int, silhouette := false) -> Mesh:
	var source := PLANTS.get_item_mesh(id)
	var kind := id%8
	if not silhouette and kind==Form.FORB:
		return source
	var far := id>=8
	var arrays := source.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var tints: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var narrow := kind==Form.SWARD or kind==Form.DRY
	if narrow or silhouette:
		vertices.clear()
		normals.clear()
		tints.clear()
		uv.clear()
		indices.clear()
	var seedling := RandomNumberGenerator.new()
	seedling.seed = 4007+kind
	var root := [.38,.31,.36,.22,.30][kind] as float
	var height := [.45,.46,.39,.18,.94][kind] as float
	var tile := [0,1,2,0,3][kind] as int
	var centers := PackedVector3Array()
	if narrow and (not far or silhouette):
		# 六个散生根盘。叶片、细穗和外围分蘖从同一点长出，俯视时仍是独立的小丛。
		# 独立抽取落点，简化投影省略单叶时也和实物位于同一根盘。
		var roots := RandomNumberGenerator.new()
		roots.seed = 4007+kind
		for tuft in 6:
			var first := tuft*2.39996+roots.randf_range(-.32,.32)
			var center := Vector3(cos(first),0.,sin(first))*sqrt(float(tuft)/5.)*roots.randf_range(.41,.63)
			centers.append(center)
			if silhouette:
				continue
			var wet := kind==Form.SWARD
			var hue := Color(.151,.208,.051) if wet else Color(.31,.223,.076)
			for blade in 8:
				var spin := first+blade*2.39996
				var heading := Vector3(cos(spin),0.,sin(spin))
				var across := Vector3(-heading.z,0.,heading.x)
				var h := height*seedling.randf_range(.39,1.14)*(1.-.051*tuft)
				var width := seedling.randf_range(.0036,.0091)
				var heel := center+heading*seedling.randf_range(.0,.039)-Vector3.UP*.027
				var lean := heading*seedling.randf_range(.056,.263)
				var knee := heel+Vector3.UP*(h*.66)+lean*.27
				var tip := heel+Vector3.UP*h+lean
				var base := vertices.size()
				vertices.append_array(PackedVector3Array([heel-across*width,heel+across*width,
						knee-across*width*.71,knee+across*width*.71,tip]))
				var t := hue*seedling.randf_range(.73,1.23)
				var normal := (heading*.65+Vector3.UP).normalized()
				for k in 5:
					normals.append(normal)
					tints.append(t)
				uv.append_array(PackedVector2Array([Vector2.ZERO,Vector2.RIGHT,Vector2(0.,.64),
						Vector2(1.,.64),Vector2(.5,1.)]))
				indices.append_array(PackedInt32Array([base,base+2,base+1,base+1,base+2,base+3,base+2,base+4,base+3]))
	var layers := 7 if silhouette else 5 if far else (14 if narrow else 7)
	for i in layers:
		var phi := i*2.4 + seedling.randf_range(-.17,.6)
		var u := Vector3(cos(phi),0.,sin(phi))
		var v := Vector3(u.z,0.,-u.x)
		# 长秆集中在丛心，外围分蘖向坡面平摊。不同高度相互穿插，避免一圈直立的片缘。
		var outer := smoothstep(.19,1.,float(i)/float(layers-1)) if narrow else .0
		var origin := v*root*(.12+.22*i)+u*seedling.randf_range(-.18,.18)
		if not centers.is_empty():
			var index := i if silhouette else i/2
			origin = centers[index]+v*root*.046 if index<centers.size() else v*root*1.52
		var tall := height*seedling.randf_range(.77,1.34)*(1.-.40*outer)
		var width := root*seedling.randf_range(.56,.93)*(1.19 if silhouette else 1.48 if far else 1.0)
		var curve := minf(tall*.42,root*(seedling.randf_range(.13,.38)+.09*outer))
		var lum := seedling.randf_range(.74,1.01)+.045*outer
		var count := 1 if far else 2
		# 分蘖面横向弯折并收束根部，贴近地面和掠视时不会出现等宽竖直纸片。
		for k in count+1:
			var t := float(k)/count
			var across := t*2.-1.
			var base := origin + u*width*across*(.48 if far else .22) + v*curve*across*across*.13
			var tip := origin + u*width*across*1.21 + v*curve*(.79+.77*across*across)
			vertices.append(base-Vector3.UP*minf(.033,.081*tall))
			vertices.append(tip+Vector3.UP*tall*seedling.randf_range(.68,1.22))
			var normal := (v*.24+u*across*.33+Vector3.UP).normalized()
			for side in 2:
				normals.append(normal)
				tints.append(Color(lum,lum,lum,0.))
				# 2..6 表示四个图集格。原型 0..1 范围留给已有叶脉 UV。
				uv.append(Vector2(2.+tile+lerpf(.014,.986,t),side))
			if k>0:
				var j := vertices.size()-4
				indices.append_array(PackedInt32Array([j,j+1,j+2,j+1,j+3,j+2]))
	# 贴图不使用法线贴图。旧切线只对应 Blender 顶点，不能复用到增加过分蘖的网格。
	arrays[Mesh.ARRAY_TANGENT] = null
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = tints
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.resource_name = source.resource_name
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return mesh


func _clear() -> void:
	for patch in _patches.values():
		if is_instance_valid(patch.node):
			patch.node.queue_free()
	_patches.clear()
	_pending.clear()
	_bins.clear()
	_index = -1
	_last = Vector2.INF
	_retry = 0


# 同一纬度带宽约 36 米，纬度越高经度格数越少，避免极区成倍增密。
static func _columns(row: int) -> int:
	return maxi(1,roundi(111320.0*cos(deg_to_rad((row+.5)/ROWS))/36.0))


func _position(key: Vector2i) -> Vector2:
	var lon := float(key.x)/_columns(key.y)
	return Vector2((lon-_origin.x)*_east,(_origin.y-key.y/ROWS)*NORTH)


func update(stream: Node3D, focus: Vector2, altitude: float, quality := 1) -> void:
	var world := stream.global_position
	_offset = Vector2(world.x,world.z)
	_base_y = world.y
	var ground: float = stream.surface_y(focus.x+world.x,focus.y+world.z)
	if not is_finite(ground) or absf(altitude-ground)>138.0:
		if _last.is_finite():
			_clear()
		return
	var now := Time.get_ticks_usec()
	if quality!=_quality:
		_quality = quality
		for patch: Dictionary in _patches.values():
			_trim(patch,focus)
	if _last.distance_squared_to(focus)>12.25 or (_retry>0 and now>=_retry):
		_schedule(stream,focus)
	if _index<0:
		if _pending.is_empty():
			return
		_begin(stream,_pending.pop_back())
	while _index<CANDIDATES*CANDIDATES:
		_site(stream,_index)
		_index += 1
		if Time.get_ticks_usec()-now >= LIMIT_US:
			return
	_finish(stream)


func _schedule(stream: Node3D,focus: Vector2) -> void:
	_last = focus
	_pending.clear()
	_retry = 0
	if _index>=0 and (_corner+Vector2(_width,-DEPTH)*.5).distance_to(focus)>REACH+34.0:
		_index = -1
		_bins.clear()
	for key: Vector2i in _patches.keys():
		var patch: Dictionary = _patches[key]
		var distance: float = focus.distance_to(patch.center)
		if distance>REACH+41.0:
			if is_instance_valid(patch.node):
				patch.node.queue_free()
			_patches.erase(key)
		else:
			_trim(patch,focus)
	var lon := _origin.x+focus.x/_east
	var row := floori((_origin.y-focus.y/NORTH)*ROWS)
	var distances := {}
	for y in range(row-4,row+5):
		var columns := _columns(y)
		var middle := floori(lon*columns)
		for x in range(middle-4,middle+5):
			var key := Vector2i(x,y)
			if _patches.has(key) or (_index>=0 and key==_key):
				continue
			var center := _position(key)+Vector2(_east/columns,-DEPTH)*.5
			var d := focus.distance_squared_to(center)
			if d>(REACH+27.0)*(REACH+27.0):
				continue
			if stream._level.get(stream._tile_key(center.x,center.y),-1)!=1:
				_retry = Time.get_ticks_usec()+330000
				continue
			distances[key] = d
			_pending.append(key)
	_pending.sort_custom(func(a,b): return distances[a]>distances[b])


func _begin(stream: Node3D,key: Vector2i) -> void:
	_key = key
	_corner = _position(key)
	_width = _east/_columns(key.y)
	_index = 0
	_bins.clear()
	var center := _corner+Vector2(_width,-DEPTH)*.5
	var lon := _origin.x+center.x/_east
	var lat := _origin.y-center.y/NORTH
	var h: float = stream.surface_y(center.x+_offset.x,center.y+_offset.y)-_base_y
	if not is_finite(h) or h < -6.0 or h>3730.0 or TG.biome_at(lon,lat,h) in [TG.B_OCEAN,TG.B_ICE,TG.B_SNOW]:
		_index = CANDIDATES*CANDIDATES
		return
	var kind := TG.landform_kind(lon,lat,h)
	_humidity = TG.moist_at(lon,lat)
	_abundance = clampf(float(TG.BiomeLib.profile_for(kind).grass)/.46,0.0,1.32)
	_river = TG.RiverSurface.profile(lon,lat)
	if _abundance<=0.0:
		_index = CANDIDATES*CANDIDATES
		return
	for i in Form.size():
		_bins.append([PackedFloat32Array(),PackedFloat32Array(),PackedFloat32Array(),PackedFloat32Array()])


func _site(stream: Node3D,index: int) -> void:
	# 每个候选点独立取样，拒绝一个点不改变周围簇的位置。
	_rng.seed = hash(_key)+index*104729
	var u := (index%CANDIDATES+_rng.randf())/CANDIDATES
	var v := (floori(float(index)/CANDIDATES)+_rng.randf())/CANDIDATES
	var p := _corner+Vector2(u*_width,-v*DEPTH)
	var at := p+_offset
	var h: float = stream.surface_y(at.x,at.y)-_base_y
	if not is_finite(h) or h<.67 or h>3650.0:
		return
	var lon := _origin.x+p.x/_east
	var lat := _origin.y-p.y/NORTH
	var r := _river
	if r.y>0.0 and r.x<r.y+190.0:
		r = TG.RiverSurface.profile(lon,lat)
	# 水网的半宽不等于岸线。芦苇只认已经细分的干岸，不能套用大树离水的退让距离。
	var bank := r.y>0.0 and r.z > -900.0 and r.x<r.y+150.0
	if bank and h < r.z+.09:
		return
	if Ecology.excluded(Vector2(lon,lat),h,Vector3.ZERO if bank else r):
		return
	var sx: float = stream.surface_y(at.x+1.0,at.y)-_base_y-h
	var sz: float = stream.surface_y(at.x,at.y+1.0)-_base_y-h
	var slope := Vector2(sx,sz).length()
	if not is_finite(slope) or slope>.77:
		return
	var wet_edge := 0.0
	if bank:
		var radius := TG.RiverSurface.bank_radius(lon,lat,r.y)
		# 小河浅岸的床面可能在名义半径以内数米就露出水面。
		wet_edge = shore(Vector3(r.x,maxf(1.0,radius-4.0),r.z),h)
	var seam := TG._vnoise(lon*1570.0,lat*1840.0,2945)
	var tuft := TG._vnoise(lon*7840.0,lat*9360.0,6197)
	var aspect := clampf(signf(lat)*sz*.28,-.12,.12)
	var wet := clampf(_humidity+wet_edge*.49+aspect+(seam-.5)*.34-.18*slope,0.0,1.0)
	var cover := density(_abundance,wet,slope,seam,tuft,h,wet_edge)
	# 深水退去的沙洲保留裸地。地势稍高的沉积带才出现成片的荻苇与低莎草。
	if wet_edge > 0.0:
		var beach := smoothstep(.065,.64,h-r.z)
		var marsh := smoothstep(.21,.62,.27*seam+.73*tuft)
		cover *= lerpf(1.0, (.49+.55*marsh)*(.79+.21*beach), wet_edge)
		cover = maxf(cover,wet_edge*(.14+.20*marsh)*(1.-smoothstep(.19,.67,slope)))
	if _rng.randf()>clampf(cover*1.65,0.0,.99):
		return
	var axis := Vector2.from_angle(TAU*(.19*seam+_rng.randf_range(-.18,.18)))
	if slope>.075:
		axis = Vector2(-sz,sx).normalized().rotated(_rng.randf_range(-.35,.35))
	var height := lerpf(.91,1.41,cover)*_rng.randf_range(.78,1.22)
	var alpine := smoothstep(2150.,3140.,h)
	var dry := clampf(.17+.74*(.61-wet)+.64*(.49-tuft)+.34*(.48-seam)+.40*alpine,.0,.96)
	height *= 1.-.44*alpine
	var group := form(wet,wet_edge,tuft,_rng.randf())
	var n := roundi(lerpf(4.0,11.5,cover)*_rng.randf_range(.72,1.28))
	var along := _rng.randf_range(1.96,3.15)
	var across := _rng.randf_range(1.23,2.32)
	if group == Form.REED:
		# 沿等高线长成狭长的苇丛，用稀疏分蘖打散边界。不给每一段水边围上篱笆。
		if slope > .018:
			axis = Vector2(-sz,sx).normalized()
		along *= 1.28
		across *= .62
		height *= lerpf(.63,1.0,tuft)
	for j in n:
		var t := _rng.randf_range(-1.0,1.0)
		var cross := _rng.randf_range(-1.0,1.0)*sqrt(maxf(0.0,1.0-t*t))
		var q := p+axis*(along*t)+axis.orthogonal()*(across*(cross+.22*t*t))
		var y: float = stream.surface_y(q.x+_offset.x,q.y+_offset.y)-_base_y
		if not is_finite(y) or y<.66 or absf(y-h)>.79*q.distance_to(p)+.035:
			continue
		if bank and y < r.z+.08:
			continue
		var species := group if _rng.randf()<.69 else form(wet,wet_edge,tuft,_rng.randf())
		var scale := height*_rng.randf_range(.62,1.31)*(1.0-.23*absf(t))
		var breadth := _rng.randf_range(.82,1.30)*lerpf(1.0,scale,.51)
		# 低草摊开遮住高丛间的地皮，稀疏斑块仍可透出泥土。
		if group==Form.REED and j%4==0:
			species = Form.SWARD
			scale *= 1.36
			breadth *= 1.17
		elif wet>.38 and group!=Form.REED and j%3==0:
			species = Form.SWARD
			breadth *= 1.19
			scale *= .78
		elif species==Form.SWARD:
			breadth *= 1.08
		var spin := _rng.randf()*TAU
		var tint := _rng.randf_range(.83,1.18)*(.88+.23*tuft)
		var trial := _rng.randf()*(.78 if species==Form.REED else 1.)
		var tier := 0 if trial<.085 else 1 if trial<.21 else 2 if trial<.50 else 3
		var at_local := Vector3(q.x-_corner.x,y-.004,q.y-_corner.y)
		_write(_bins[species][tier],at_local,sx,sz,breadth,scale,spin,dry,tint,SOFTNESS[species],RANGE_M[tier]-_rng.randf_range(.0,5.0))


static func shore(r: Vector3,h: float) -> float:
	if r.y<=0.0 or h<=r.z+.08 or r.x<=r.y:
		return 0.0
	return (1.0-smoothstep(9.0,43.0,r.x-r.y))*(1.0-smoothstep(1.6,3.7,h-r.z))


static func density(abundance: float,wet: float,slope: float,broad: float,tuft: float,h: float,bank: float) -> float:
	var cover := smoothstep(.16,.75,broad*.61+tuft*.39+(wet-.54)*.28)
	var cold := 1.0-smoothstep(2450.0,3650.0,h)
	var relief := 1.0-smoothstep(.19,.77,slope)
	return clampf((.14+.89*cover)*abundance*(.55+.67*wet)+.36*bank,0.0,1.0)*cold*relief


static func form(wet: float,bank: float,tuft: float,roll: float) -> int:
	if bank>.18 and roll<bank*.72:
		return Form.REED
	if roll<clampf(.60-wet*.89+(.51-tuft)*.37,0.0,.84):
		return Form.DRY
	if roll>.948 and wet>.43:
		return Form.FORB
	if roll>.719 and tuft>.30:
		return Form.OATS
	return Form.SWARD


# 每个实例 3 行仿射矩阵和一组材质参数。根盘随坡贴地，穗秆保留向上的生长方向。
static func _write(out: PackedFloat32Array,p: Vector3,sx: float,sz: float,w: float,h: float,spin: float,dry: float,tint: float,flex: float,reach: float) -> void:
	var a := cos(spin)*w
	var b := sin(spin)*w
	out.append_array(PackedFloat32Array([
		a,0.0,b,p.x, sx*a-sz*b,h,sx*b+sz*a,p.y, -b,0.0,a,p.z,
		dry,tint,flex,reach
	]))


func _finish(stream: Node3D) -> void:
	var center := _corner+Vector2(_width,-DEPTH)*.5
	var patch := {"center":center,"node":null,"groups":[],"far":false}
	for i in _bins.size():
		var counts := PackedInt32Array()
		var data := PackedFloat32Array()
		for batch: PackedFloat32Array in _bins[i]:
			data.append_array(batch)
			counts.append(data.size()>>4)
		if data.is_empty():
			continue
		if patch.node == null:
			patch.node = Node3D.new()
			patch.node.position = Vector3(_corner.x,0.0,_corner.y)
			stream.add_child(patch.node)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = _variant[i]
		mm.instance_count = data.size()>>4
		mm.buffer = data
		var group := MultiMeshInstance3D.new()
		group.name = "Herbs" + str(i)
		group.multimesh = mm
		group.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		group.material_override = _mat
		group.extra_cull_margin = .65
		patch.node.add_child(group)
		patch.groups.append({"node":group,"counts":counts,"form":i,"data":data,"shadow":null})
	_patches[_key] = patch
	_trim(patch,_last)
	_bins.clear()
	_index = -1


## 均衡档在近处用七个透光叶簇代替整株投影。直接复用落点缓冲，避免从显卡读回。
func _shadow(group: Dictionary,enabled: bool) -> void:
	var proxy: MultiMeshInstance3D = group.shadow
	if proxy==null and enabled:
		var mesh := MultiMesh.new()
		mesh.transform_format = MultiMesh.TRANSFORM_3D
		mesh.use_custom_data = true
		mesh.mesh = _silhouette[group.form]
		mesh.instance_count = group.data.size()>>4
		mesh.buffer = group.data
		proxy = MultiMeshInstance3D.new()
		proxy.name = "GrassShadow"+str(group.form)
		proxy.multimesh = mesh
		proxy.material_override = _mat
		proxy.extra_cull_margin = .65
		proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		group.node.add_child(proxy)
		group.shadow = proxy
		group.data = PackedFloat32Array()
	if proxy and proxy.visible!=enabled:
		proxy.visible = enabled


func _trim(patch: Dictionary,focus: Vector2) -> void:
	# 到单元最近点的距离，留出丛缘和两次更新之间的移动量。分级有滞后，避免边缘来回切换。
	var offset := (focus-Vector2(patch.center)).abs()-Vector2(18.3,DEPTH*.5)
	var edge := offset.max(Vector2.ZERO).length()-7.8
	var far := edge>(16.0 if patch.far else 22.0)
	# 每格只提交一次阴影开关。叶片在顶点阶段按镜头距离逐渐收回投影。
	var shadow := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _quality==2 and edge<=23.:
		shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var last := -1
	for i in RANGE_M.size():
		if edge<=RANGE_M[i]:
			last = i
	for group: Dictionary in patch.groups:
		var herbs: MultiMeshInstance3D = group.node
		var mesh := herbs.multimesh
		_shadow(group,_quality==1 and edge<=13.)
		if herbs.cast_shadow!=shadow:
			herbs.cast_shadow = shadow
		if far!=patch.far:
			mesh.mesh = _variant[group.form+(8 if far else 0)]
		var count: int = group.counts[last] if last>=0 else 0
		if mesh.visible_instance_count!=count:
			mesh.visible_instance_count = count
	patch.far = far
