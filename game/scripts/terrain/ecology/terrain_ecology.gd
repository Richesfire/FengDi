extends RefCounted
## 地理坐标确定候选簇。按实际三角面检查落点，工作线程不接触场景树或渲染资源。
const TG := preload("res://scripts/terrain/terrain_gen.gd")
const Terrain := preload("res://scripts/terrain/terrain.gd")
const Grid := preload("res://scripts/terrain/terrain_grid.gd")
const SIZE := Grid.TILE_M
const G := Grid.FINE
const STEP := SIZE/(G-1)
const ROCK := 100
const GRAVEL := ROCK+7 # 坡积角砾与水磨卵砾共用非碰撞编号，按子类分批。
const SHRUB := 200
const CELLS := Vector2(1750.0,1950.0)
var _hs: PackedFloat32Array
var _ground: PackedFloat32Array
var _offset: Vector2
var _origin: Vector2
var _east: float
var _batches := {}
var _rng := RandomNumberGenerator.new()
var _halo := {}


# 簇心可能在相邻块里。按实际细格和锁边规则补算界外点，不能把整条带压到本块边上。
func _sample(x: int,z: int) -> float:
	if x>=0 and x<G and z>=0 and z<G:
		return _hs[z*G+x]
	var k := Vector2i(x,z)
	if _halo.has(k):
		return _halo[k]
	var h: float
	if x%(G-1)==0 and z%2!=0:
		h = 0.5*(_sample(x,z-1)+_sample(x,z+1))
	elif z%(G-1)==0 and x%2!=0:
		h = 0.5*(_sample(x-1,z)+_sample(x+1,z))
	else:
		h = TG.height_ll(_origin.x+(_offset.x+x*STEP)/_east,_origin.y-(_offset.y+z*STEP)/110540.0,0.0)
	_halo[k] = Vector2(h,0.0).x
	return _halo[k]


func surface(x: float,z: float) -> Vector4:
	var ix := floori(x/STEP)
	var iz := floori(z/STEP)
	var u := x/STEP-ix
	var v := z/STEP-iz
	var a := _sample(ix,iz)
	var b := _sample(ix+1,iz)
	var c := _sample(ix,iz+1)
	var d := _sample(ix+1,iz+1)
	var h := a+(b-a)*u+(c-a)*v if u+v<=1.0 else d+(b-d)*(1.0-v)+(c-d)*(1.0-u)
	var i := roundi(x/STEP)
	var j := roundi(z/STEP)
	var bulge := _sample(i,j)-0.25*(_sample(i-1,j)+_sample(i+1,j)+_sample(i,j-1)+_sample(i,j+1))
	return Vector4(h,lerpf(b-a,d-c,v)/STEP,lerpf(c-a,d-b,u)/STEP,bulge)


func _ll(p: Vector2) -> Vector2:
	return Vector2(_origin.x+(_offset.x+p.x)/_east,_origin.y-(_offset.y+p.y)/110540.0)


static func excluded(ll: Vector2,h: float,r: Vector3) -> bool:
	return h < 0.65 or (r.y>0.0 and (r.x<r.y+3.0 or (r.x<r.y+150.0 and h<r.z+0.8))) \
			or TG.city_blend(ll.x,ll.y).x>0.01 or TG.in_town(ll.x,ll.y) or TG.in_settlement(ll.x,ll.y)


static func site(ll: Vector2, s: Vector4, bank: bool, density: float, profile: Dictionary) -> Vector3:
	var grade := Vector2(s.y,s.z).length()
	var broad := TG._vnoise(ll.x*285.0,ll.y*335.0,2941)
	var canopy := TG._vnoise(ll.x*1010.0,ll.y*1200.0,7842)
	var shade := clampf(s.w*(-0.067)+signf(ll.y)*s.z*0.31,-0.26,0.29)
	var cover := smoothstep(0.32,0.71,broad*0.65+canopy*0.35+shade+(0.21 if bank else 0.0))
	var tree_pref := clampf(float(profile.tree),0.0,1.0)
	var rock_pref := clampf(float(profile.rock),0.0,1.0)
	var shrub_pref := clampf(float(profile.shrub),0.0,1.0)
	var tree_line := clampf(3950.0-absf(ll.y)*39.0,600.0,3600.0)
	# 开阔的低海拔平原以成片林带和林窗为主，山地、河谷有不同的密度上限。
	var upland := maxf(smoothstep(600.0,1350.0,s.x),smoothstep(0.03,0.25,grade))
	var forest := (density*lerpf(0.33,1.72,upland)+(0.42 if bank else 0.0))*cover
	if not bank and density<0.91:
		forest *= lerpf(0.26,1.0,maxf(upland,smoothstep(0.43,0.72,broad)))
	forest *= clampf(sqrt(tree_pref/0.12),0.0,1.6)
	forest *= (1.0-smoothstep(0.4,0.83,grade))*(1.0-smoothstep(tree_line-430.0,tree_line,s.x))
	var stone := smoothstep(0.21,0.68,grade+clampf(s.w*0.045,-0.14,0.24))
	stone *= clampf(0.54+rock_pref*4.6,0.0,1.35)
	stone *= smoothstep(0.27,0.76,TG._vnoise(ll.x*490.0,ll.y*570.0,5921))*(1.0-0.58*cover)
	var scrub := (0.025+density*0.34)*(1.0-smoothstep(0.08,0.56,absf(cover-0.43)))*(1.0-smoothstep(0.46,0.84,grade))
	scrub *= clampf(shrub_pref/0.09,0.0,1.55)
	return Vector3(clampf(forest,0.0,0.93),clampf(stone,0.0,1.0),scrub)


func _pick(weights: Array) -> int:
	var total := 0.0
	for pair in weights:
		total += float(pair[1])
	var roll := _rng.randf()*total
	for pair in weights:
		roll -= float(pair[1])
		if roll<=0.0:
			return int(pair[0])
	return 2


func _put(kind: int,p: Vector2,y: float,basis: Basis,tint: Color,subtype := 0) -> void:
	# 每平方千米按物种批绘，缩小灌木、碎石的可见包围盒。
	var group := Vector2i(kind,int(p.x/1000.0)+int(p.y/1000.0)*2+subtype*4)
	if not _batches.has(group):
		_batches[group] = [[],[]]
	_batches[group][0].append(Transform3D(basis,Vector3(p.x,y,p.y)))
	_batches[group][1].append(tint)


# 岩体读取脚下那个三角面的梯度。尤其是小卵石，平滑法线会让两端悬空。
func _rock_ground(p: Vector2) -> Vector3:
	if not _ground.is_empty() and p.x>=0.0 and p.y>=0.0 and p.x<SIZE and p.y<SIZE:
		return Grid.face(_ground,p.x,p.y)
	var x := floori(p.x/STEP)
	var z := floori(p.y/STEP)
	var u := p.x/STEP-x
	var v := p.y/STEP-z
	var b := _sample(x+1,z)
	var c := _sample(x,z+1)
	if u+v<=1.0:
		var a := _sample(x,z)
		return Vector3(a+(b-a)*u+(c-a)*v,(b-a)/STEP,(c-a)/STEP)
	var d := _sample(x+1,z+1)
	return Vector3(d+(b-d)*(1.0-v)+(c-d)*(1.0-u),(d-c)/STEP,(d-b)/STEP)


# 同一段山坡共用一套节理。石种取决于地貌，局部层理方向随等高线弯转。
static func rock_family(landform: int,grade: float,field: float) -> int:
	match landform:
		TG.LF_MTN_GRANITE,TG.LF_GLACIAL,TG.LF_MTN_ICE:
			return 0
		TG.LF_KARST,TG.LF_MTN_KARST,TG.LF_MTN_VOLCANIC:
			return 2
		TG.LF_LOESS,TG.LF_MTN_LOESS,TG.LF_HILL_LOESS,TG.LF_HILL_RED,TG.LF_HILL_DANXIA,TG.LF_YARDANG:
			# 黄土覆盖的陡切面偶有下伏硬岩露出。大尺度连续场控制同一片山坡的变化。
			return 2 if grade>0.61 and field<0.38 else 4
	if grade>0.62 or field<0.28:
		return 2
	return 4 if field>0.61 else 0


static func _rock_frame(g: Vector3,along: Vector2,lean: float,yaw: float) -> Basis:
	var axis := Vector3(along.x,0.0,along.y)
	var up := Vector3(-g.y*lean,1.0,-g.z*lean).normalized()
	var face := axis.cross(up).normalized()
	return Basis(up.cross(face),up,face).rotated(up,yaw)


func _rock_clump(center: Vector2,s: Vector4,ll: Vector2,lf: int,salt: int) -> void:
	var slope := Vector2(s.y,s.z)
	if slope.length_squared()<0.012:
		return
	_rng.seed = salt
	var fall := -slope.normalized()
	var field := TG._vnoise(ll.x*158.0,ll.y*183.0,8721)
	var family := rock_family(lf,slope.length(),field)
	var along := fall.orthogonal().rotated(0.36*(field-0.5))
	var r := _rng.randf_range(4.3,9.5)
	var side := 1.0 if _rng.randf()<0.5 else -1.0
	var tilt := _rng.randf_range(-0.19,0.19)
	var warm := _rng.randf_range(0.86,1.06)
	var tint := [Color(1.04,1.02,0.97),Color(0.89,0.94,0.99),Color(1.08,0.96,0.81)][family/2] as Color
	var main := _rng.randi_range(0,1)
	var large := _rng.randi_range(2,4)
	var loose := _rng.randi_range(2,5)
	for j in large+loose:
		# 独立种子让跨边界的同一簇在两个工作线程里得到相同落点。
		_rng.seed = salt+7919*(j+1)
		var solid := j<large
		var span := 0.0
		var drop := 0.0
		var size := r
		match j:
			0:
				span = _rng.randf_range(-0.17,0.17)
				drop = _rng.randf_range(-0.18,0.12)
			1:
				span = side*_rng.randf_range(0.96,1.75)
				drop = _rng.randf_range(-0.66,0.34)
				size *= _rng.randf_range(0.48,0.81)
			2 when solid:
				span = -side*_rng.randf_range(1.08,1.94)
				drop = _rng.randf_range(-0.5,0.69)
				size *= _rng.randf_range(0.42,0.77)
			3 when solid:
				span = _rng.randf_range(-1.18,1.18)
				drop = _rng.randf_range(-1.33,-0.83)
				size *= _rng.randf_range(0.41,0.85)
			_:
				# 崩落的小片朝坡下摊开，离露头越远越细。
				drop = _rng.randf_range(0.77,2.46)
				span = _rng.randf_range(-1.0,1.0)*(0.81+0.68*drop)
				size = _rng.randf_range(0.39,1.14)*(1.30-0.26*drop)
		var p := center+r*(along*span+fall*drop)
		if p.x<0.0 or p.x>=SIZE or p.y<0.0 or p.y>=SIZE:
			continue
		var g := _rock_ground(p)
		if solid and Vector2(g.y,g.z).length_squared()<0.013:
			continue
		var geo := _ll(p)
		var river := TG.RiverSurface.profile(geo.x,geo.y)
		if excluded(geo,g.x,river) or (river.y>0.0 and river.x<river.y+size*1.8+3.0):
			continue
		var c: Color = tint*warm*_rng.randf_range(0.92,1.08)
		if not solid:
			var frame := _rock_frame(g,along,1.0,_rng.randf()*TAU)
			c.a = 0.75
			_put(GRAVEL,p,g.x-size*0.048,frame.scaled_local(Vector3(size,0.66*size,size)),c)
			continue
		var variant := family+(main+j)%2
		var frame := _rock_frame(g,along,0.76,tilt+_rng.randf_range(-0.12,0.12))
		var height := _rng.randf_range(0.72,0.99)*(1.23 if family==2 else 1.0)
		frame = frame.scaled_local(size*Vector3(_rng.randf_range(1.06,1.53),height,_rng.randf_range(0.70,1.01)))
		# 露头中心与下坡侧都埋入实际三角面，避免凸脊两边看见裸露的底板。
		var y := g.x-size*0.15
		var foot := frame.z*0.67
		y = minf(y,_rock_ground(p+Vector2(foot.x,foot.z)).x-foot.y-size*0.08)
		c.a = float(family)*0.125
		_put(ROCK+variant,p,y,frame,c)


static func bank_band(geo: Vector2,h: float,river: Vector3) -> bool:
	if river.y<=0.0 or river.z<=-900.0 or h<river.z+0.8 or h>river.z+3.8:
		return false
	var radius := TG.RiverSurface.bank_radius(geo.x,geo.y,river.y)
	return river.x>=maxf(radius+2.0,river.y+3.0) and river.x<=radius+clampf(radius*0.33,22.0,62.0)+29.0


func _bank_gravel(center: Vector2,s: Vector4,salt: int) -> void:
	_rng.seed = salt
	if _rng.randf()>0.58:
		return
	var along := Vector2(-s.y,-s.z).orthogonal().normalized()
	if along.is_zero_approx():
		along = Vector2.from_angle(_rng.randf()*TAU)
	var count := _rng.randi_range(3,8)
	for j in count:
		_rng.seed = salt+7919*(j+1)
		var p := center+along*_rng.randf_range(-12.0,12.0)+along.orthogonal()*_rng.randf_range(-3.1,3.1)
		if p.x<0.0 or p.x>=SIZE or p.y<0.0 or p.y>=SIZE:
			continue
		var g := _rock_ground(p)
		if Vector2(g.y,g.z).length_squared()>0.055:
			continue
		var geo := _ll(p)
		var river := TG.RiverSurface.profile(geo.x,geo.y)
		if not bank_band(geo,g.x,river) or excluded(geo,g.x,river):
			continue
		# 与岸草共用疏密场，密苇丛里减少会被完全盖住的碎砾。
		if TG._vnoise(geo.x*1570.0,geo.y*1840.0,2945)>0.64 and TG._vnoise(geo.x*7840.0,geo.y*9360.0,6197)>0.48:
			continue
		var r := _rng.randf_range(0.37,1.06)
		var frame := _rock_frame(g,along,1.0,_rng.randf()*TAU)
		frame = frame.scaled_local(Vector3(r,0.75*r,0.82*r))
		var value := _rng.randf_range(0.72,1.05)
		_put(GRAVEL,p,g.x-0.023*r,frame,Color(value,value*0.96,value*0.89,1.0),1)


func _clump(center: Vector2, s: Vector4, kind: int, count: int, span: float, salt: int) -> void:
	var shrub := kind>=SHRUB
	var fall := Vector2(-s.y,-s.z).normalized()
	var along := Vector2.from_angle(_rng.randf()*TAU)
	if Vector2(s.y,s.z).length()>0.10:
		along = fall.orthogonal().rotated(0.46*sin(float(salt%8191)))
	var bend := _rng.randf_range(-0.45,0.45)
	var size := _rng.randf_range(0.74,1.25)
	for j in count:
		# 每个成员使用独立序列，另一个地块跳过不归它的成员不会改变剩余落点。
		_rng.seed = salt+7919*j
		var t := _rng.randf_range(-1.0,1.0)
		var across := _rng.randf_range(-0.56,0.56)+bend*t*t
		# 丛缘稀疏，林内有小片更新和幼树，避免按矩形等密度填满。
		across *= sqrt(maxf(0.0,1.0-t*t))
		var p := center+span*(along*t+along.orthogonal()*across)
		if p.x<0.0 or p.x>=SIZE or p.y<0.0 or p.y>=SIZE:
			continue
		var loc := _rock_ground(p)
		var slope := Vector2(loc.y,loc.z).length()
		if slope>0.82:
			continue
		var ll := _ll(p)
		if excluded(ll,loc.x,TG.RiverSurface.profile(ll.x,ll.y)):
			continue
		var scale := size*_rng.randf_range(0.62,1.36)
		if shrub:
			scale *= 0.58+0.37*(1.0-absf(t))
		else:
			scale *= (0.57 if _rng.randf()<0.18 else 1.09)
		var broad := _rng.randf_range(0.87,1.25)*scale
		var frame := Basis(Vector3.UP,_rng.randf()*TAU).scaled_local(Vector3(broad,scale,broad))
		var tint := _rng.randf_range(0.83,1.17)
		_put(kind,p,loc.x-0.14*scale,frame,Color(tint*_rng.randf_range(0.88,1.13),tint,tint*_rng.randf_range(0.79,1.08)))


func generate(key: Vector2i,origin: Vector2,heights: PackedFloat32Array,ground := PackedFloat32Array()) -> Dictionary:
	_hs = heights
	_ground = ground
	_origin = origin
	_offset = Vector2(key)*SIZE
	_east = 111320.0*cos(deg_to_rad(origin.y))
	var nw := _ll(Vector2(-78,-78))*CELLS
	var se := _ll(Vector2(SIZE+78,SIZE+78))*CELLS
	for iy in range(floori(se.y),floori(nw.y)+1):
		for ix in range(floori(nw.x),floori(se.x)+1):
			var salt := hash(Vector2i(ix,iy))
			_rng.seed = salt
			var lon := (ix+_rng.randf())/CELLS.x
			var lat := (iy+_rng.randf())/CELLS.y
			var ll := Vector2(lon,lat)
			var center := Vector2((lon-origin.x)*_east,(origin.y-lat)*110540.0)-_offset
			var s := surface(center.x,center.y)
			if s.x<0.0 or s.x>4700.0:
				continue
			var river := TG.RiverSurface.profile(lon,lat)
			var bank := river.y>0.0 and river.x<river.y+155.0 and s.x>river.z+0.7
			var biome := TG.biome_at(lon,lat,s.x)
			if biome in [TG.B_OCEAN,TG.B_ICE,TG.B_SNOW]:
				continue
			var lf := TG.landform_kind(lon,lat,s.x)
			var chance := site(ll,s,bank,TG.tree_density(biome),TG.BiomeLib.profile_for(lf))
			var roll := _rng.randf()
			var rocky := 0.0 if bank else chance.y*0.52
			if roll < rocky:
				_rock_clump(center,s,ll,lf,salt+73)
			elif roll < rocky+chance.x:
				var mix := Terrain.tree_mix(TG._bands(biome),s.x,lf)
				var kind := _pick(mix)
				if bank and absf(lat)<52.0 and absf(lat)>22.0 and _rng.randf()<0.7:
					kind = 7 if _rng.randf()<0.65 else 8
				var count := _rng.randi_range(7,16)+roundi(14*chance.x)
				_clump(center,s,kind,count,_rng.randf_range(25,49),salt+149)
			elif roll < rocky+chance.x+chance.z and s.x<3000.0:
				var kind := 8 if bank else (6 if TG._bands(biome).y<2 else (3 if s.x<1450.0 else 7))
				_clump(center,s,SHRUB+kind,_rng.randi_range(4,12),_rng.randf_range(7,23),salt+419)
			if bank and bank_band(ll,s.x,river):
				_bank_gravel(center,s,salt+977)
	return _batches
