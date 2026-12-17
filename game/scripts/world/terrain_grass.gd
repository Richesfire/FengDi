extends RefCounted
## 草丛只围绕当前视点生成，位置由固定的经纬小格决定。每帧至多新装一格。
const TG := preload("res://scripts/world/terrain_gen.gd")
const Ecology := preload("res://scripts/world/terrain_ecology.gd")
const GRID := Vector2(2500.0,3000.0)
var _patches := {}
var _mesh: Mesh
var _mat: ShaderMaterial
var _textures := {}
var _origin: Vector2
var _east: float


func reset(terrain: Node3D, origin: Vector2) -> void:
	for patch in _patches.values():
		if is_instance_valid(patch):
			patch.queue_free()
	_patches.clear()
	_origin = origin
	_east = 111320.0*cos(deg_to_rad(origin.y))
	_mesh = terrain._make_grass_card(0.67,0.49,0.21)
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://shaders/grass.gdshader")
	var path: String = terrain._grass_sheet_for_climate()
	if not _textures.has(path):
		var img := Image.load_from_file(terrain._abs_path(path))
		if img!=null and not img.is_empty():
			img.fix_alpha_edges()
			img.generate_mipmaps()
			_textures[path] = ImageTexture.create_from_image(img)
		else:
			_textures[path] = terrain._make_grass_tex()
	_mat.set_shader_parameter("albedo_tex",_textures[path])
	_mat.set_shader_parameter("streamed",true)
	_mat.set_shader_parameter("wind_strength",0.42)


func update(stream: Node3D, focus: Vector2, altitude: float) -> void:
	var ll := TG.lonlat_of(focus.x,focus.y,_origin.x,_origin.y)
	var center := Vector2i((ll*GRID).floor())
	var ground: float = stream.surface_y(focus.x+stream.global_position.x,focus.y+stream.global_position.z)
	var near := is_finite(ground) and absf(altitude-ground)<155.0
	for key: Vector2i in _patches.keys():
		if not near or (key-center).length_squared()>18:
			if is_instance_valid(_patches[key]):
				_patches[key].queue_free()
			_patches.erase(key)
	if not near:
		return
	for r in 4:
		for j in range(-r,r+1):
			for i in range(-r,r+1):
				var key := center+Vector2i(i,j)
				if maxi(absi(i),absi(j))!=r or i*i+j*j>12 or _patches.has(key):
					continue
				var p := Vector2((key.x/GRID.x-_origin.x)*_east,(_origin.y-key.y/GRID.y)*110540.0)
				if stream._level.get(stream._tile_key(p.x,p.y),-1)!=1:
					continue
				_fill(stream,key,p)
				return


func _fill(stream: Node3D,key: Vector2i,p: Vector2) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key)
	var xf := []
	var info := []
	var world := Vector2(stream.global_position.x,stream.global_position.z)
	var ll := Vector2(key)/GRID
	var humidity := TG.moist_at(ll.x,ll.y)
	var kind := TG.landform_kind(ll.x,ll.y,TG.base_height(ll.x,ll.y))
	var abundance := clampf(float(TG.BiomeLib.profile_for(kind).grass),0.0,1.0)
	var w := _east/GRID.x
	var d := 110540.0/GRID.y
	for i in roundi(134.0*clampf(abundance/0.46,0.0,1.3)):
		var q := p+Vector2(rng.randf()*w,-rng.randf()*d)
		var a: float = stream.surface_y(q.x+world.x,q.y+world.y)
		if not is_finite(a) or a<0.7 or a>3100.0:
			continue
		var center := TG.lonlat_of(q.x,q.y,_origin.x,_origin.y)
		var river := TG.RiverSurface.profile(center.x,center.y)
		var bank := river.y>0.0 and river.x<river.y+80.0
		var wet := clampf(humidity+(0.22 if bank else 0.0),0.0,1.0)
		var cover := TG._vnoise(center.x*5300.0,center.y*6100.0,2945)
		if cover+wet*0.68<0.54 or Ecology.excluded(center,a,river):
			continue
		var variant := rng.randi_range(0,1) if wet>0.47 else rng.randi_range(1,3)
		for j in rng.randi_range(3,9):
			var pt := q+Vector2.from_angle(rng.randf()*TAU)*rng.randf_range(0.0,2.2)
			var h: float = stream.surface_y(pt.x+world.x,pt.y+world.y)
			if not is_finite(h) or absf(h-a)>0.68*q.distance_to(pt) or (bank and h<river.z+0.5):
				continue
			var scale := rng.randf_range(0.43,1.42)*(0.46+0.72*cover)
			var basis := Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3.ONE*scale)
			xf.append(Transform3D(basis,Vector3(pt.x-p.x,h-stream.global_position.y-0.055,pt.y-p.y)))
			info.append(Color(variant*0.25,rng.randi_range(0,3)*0.25,rng.randf_range(0.74,1.04)))
	_patches[key] = null
	if xf.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = _mesh
	mm.instance_count = xf.size()
	for i in xf.size():
		mm.set_instance_transform(i,xf[i])
		mm.set_instance_custom_data(i,info[i])
	var patch := MultiMeshInstance3D.new()
	patch.multimesh = mm
	patch.position = Vector3(p.x,0.0,p.y)
	patch.material_override = _mat
	patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	stream.add_child(patch)
	_patches[key] = patch
