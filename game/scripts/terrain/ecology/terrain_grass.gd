extends RefCounted
## 只在相机附近铺设预制草本。每个经纬小格的落点可独立复算。
## 跨帧推进同一格，细地形未就绪时不在粗地形上抢种。
const TG := preload("res://scripts/terrain/terrain_gen.gd")
const Ecology := preload("res://scripts/terrain/ecology/terrain_ecology.gd")
const PLANTS := preload("res://assets/trees/meadow.res")
const WIND := preload("res://shaders/meadow.gdshader")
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


func reset(_terrain: Node3D, origin: Vector2) -> void:
	_clear()
	_origin = origin
	_east = 111320.0*cos(deg_to_rad(origin.y))
	_mat = ShaderMaterial.new()
	_mat.shader = WIND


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


func update(stream: Node3D, focus: Vector2, altitude: float) -> void:
	var world := stream.global_position
	_offset = Vector2(world.x,world.z)
	_base_y = world.y
	var ground: float = stream.surface_y(focus.x+world.x,focus.y+world.z)
	if not is_finite(ground) or absf(altitude-ground)>138.0:
		if _last.is_finite():
			_clear()
		return
	var now := Time.get_ticks_usec()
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
	if Ecology.excluded(Vector2(lon,lat),h,r):
		return
	var sx: float = stream.surface_y(at.x+1.0,at.y)-_base_y-h
	var sz: float = stream.surface_y(at.x,at.y+1.0)-_base_y-h
	var slope := Vector2(sx,sz).length()
	if not is_finite(slope) or slope>.77:
		return
	var wet_edge := shore(r,h)
	var seam := TG._vnoise(lon*1570.0,lat*1840.0,2945)
	var tuft := TG._vnoise(lon*7840.0,lat*9360.0,6197)
	var aspect := clampf(signf(lat)*sz*.28,-.12,.12)
	var wet := clampf(_humidity+wet_edge*.49+aspect+(seam-.5)*.34-.18*slope,0.0,1.0)
	var cover := density(_abundance,wet,slope,seam,tuft,h,wet_edge)
	if _rng.randf()>clampf(cover*1.65,0.0,.99):
		return
	var axis := Vector2.from_angle(TAU*(.19*seam+_rng.randf_range(-.18,.18)))
	if slope>.075:
		axis = Vector2(-sz,sx).normalized().rotated(_rng.randf_range(-.35,.35))
	var height := lerpf(.68,1.29,cover)*_rng.randf_range(.78,1.19)
	var dry := clampf(.28+.70*(.57-wet)+.43*(.48-tuft),.0,.92)
	var group := form(wet,wet_edge,tuft,_rng.randf())
	var n := roundi(lerpf(4.0,12.5,cover)*_rng.randf_range(.72,1.28))
	var along := _rng.randf_range(1.65,2.68)
	var across := _rng.randf_range(.81,1.52)
	for j in n:
		var t := _rng.randf_range(-1.0,1.0)
		var cross := _rng.randf_range(-1.0,1.0)*sqrt(maxf(0.0,1.0-t*t))
		var q := p+axis*(along*t)+axis.orthogonal()*(across*(cross+.22*t*t))
		var y: float = stream.surface_y(q.x+_offset.x,q.y+_offset.y)-_base_y
		if not is_finite(y) or y<.66 or absf(y-h)>.79*q.distance_to(p)+.035:
			continue
		if r.y>0.0 and r.x<r.y+154.0 and (y<r.z+.80 or r.x-r.y<3.1+q.distance_to(p)):
			continue
		var species := group if _rng.randf()<.69 else form(wet,wet_edge,tuft,_rng.randf())
		var scale := height*_rng.randf_range(.62,1.31)*(1.0-.23*absf(t))
		var breadth := _rng.randf_range(.82,1.30)*lerpf(1.0,scale,.51)
		# 低草摊开遮住高丛间的地皮，稀疏斑块仍可透出泥土。
		if wet>.38 and group!=Form.REED and j%3==0:
			species = Form.SWARD
			breadth *= 1.51
			scale *= .62
		elif species==Form.SWARD:
			breadth *= 1.17
		var spin := _rng.randf()*TAU
		var tint := _rng.randf_range(.79,1.19)*(.86+.22*tuft)
		var trial := _rng.randf()
		var tier := 0 if trial<.085 else 1 if trial<.21 else 2 if trial<.50 else 3
		var at_local := Vector3(q.x-_corner.x,y-.012,q.y-_corner.y)
		_write(_bins[species][tier],at_local,sx,sz,breadth,scale,spin,dry,tint,SOFTNESS[species],RANGE_M[tier]-_rng.randf_range(.0,5.0))


static func shore(r: Vector3,h: float) -> float:
	if r.y<=0.0 or h<=r.z+.8 or r.x<=r.y+3.0:
		return 0.0
	return (1.0-smoothstep(9.0,54.0,r.x-r.y))*(1.0-smoothstep(3.0,14.0,h-r.z))


static func density(abundance: float,wet: float,slope: float,broad: float,tuft: float,h: float,bank: float) -> float:
	var cover := smoothstep(.16,.75,broad*.61+tuft*.39+(wet-.54)*.28)
	var cold := 1.0-smoothstep(2450.0,3650.0,h)
	var relief := 1.0-smoothstep(.19,.77,slope)
	return clampf((.14+.89*cover)*abundance*(.55+.67*wet)+.36*bank,0.0,1.0)*cold*relief


static func form(wet: float,bank: float,tuft: float,roll: float) -> int:
	if bank>.18 and roll<bank*.78:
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
		mm.mesh = PLANTS.get_item_mesh(i)
		mm.instance_count = data.size()>>4
		mm.buffer = data
		var group := MultiMeshInstance3D.new()
		group.name = "Herbs" + str(i)
		group.multimesh = mm
		group.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		group.material_override = _mat
		group.extra_cull_margin = .65
		patch.node.add_child(group)
		patch.groups.append([mm,counts,i])
	_patches[_key] = patch
	_trim(patch,_last)
	_bins.clear()
	_index = -1


static func _trim(patch: Dictionary,focus: Vector2) -> void:
	# 到单元最近点的距离，留出丛缘和两次更新之间的移动量。分级有滞后，避免边缘来回切换。
	var offset := (focus-Vector2(patch.center)).abs()-Vector2(18.3,DEPTH*.5)
	var edge := offset.max(Vector2.ZERO).length()-7.8
	var far := edge>(16.0 if patch.far else 22.0)
	var last := -1
	for i in RANGE_M.size():
		if edge<=RANGE_M[i]:
			last = i
	for group: Array in patch.groups:
		var mesh: MultiMesh = group[0]
		if far!=patch.far:
			mesh.mesh = PLANTS.get_item_mesh(group[2]+(8 if far else 0))
		var count: int = group[1][last] if last>=0 else 0
		if mesh.visible_instance_count!=count:
			mesh.visible_instance_count = count
	patch.far = far
