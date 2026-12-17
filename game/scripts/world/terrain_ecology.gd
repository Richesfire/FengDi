extends RefCounted
## 地理坐标确定候选簇。按实际三角面检查落点，工作线程不接触场景树或渲染资源。
const TG := preload("res://scripts/world/terrain_gen.gd")
const Terrain := preload("res://scripts/world/terrain.gd")
const Grid := preload("res://scripts/world/terrain_grid.gd")
const SIZE := Grid.TILE_M
const G := Grid.FINE
const STEP := SIZE/(G-1)
const ROCK := 100
const SHRUB := 200
const CELLS := Vector2(1750.0,1950.0)
var _hs: PackedFloat32Array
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


func _put(kind: int,p: Vector2,y: float,basis: Basis,tint: Color) -> void:
	# 每平方千米按物种批绘，缩小灌木、碎石的可见包围盒。
	var group := Vector2i(kind,int(p.x/1000.0)+int(p.y/1000.0)*2)
	if not _batches.has(group):
		_batches[group] = [[],[]]
	_batches[group][0].append(Transform3D(basis,Vector3(p.x,y,p.y)))
	_batches[group][1].append(tint)


func _clump(center: Vector2, s: Vector4, kind: int, count: int, span: float, salt: int) -> void:
	var stone := kind>=ROCK and kind<SHRUB
	var shrub := kind>=SHRUB
	var fall := Vector2(-s.y,-s.z).normalized()
	var along := fall.orthogonal() if stone else Vector2.from_angle(_rng.randf()*TAU)
	if not stone and Vector2(s.y,s.z).length()>0.10:
		along = fall.orthogonal().rotated(0.46*sin(float(salt%8191)))
	var bend := _rng.randf_range(-0.45,0.45)
	var size := _rng.randf_range(0.74,1.25)
	for j in count:
		# 每个成员使用独立序列，另一个地块跳过不归它的成员不会改变剩余落点。
		_rng.seed = salt+7919*j
		var t := _rng.randf_range(-1.0,1.0)
		if stone and j<4:
			t = (float(j)-1.5)*0.43+_rng.randf_range(-0.13,0.13)
		var across := _rng.randf_range(-0.56,0.56)+bend*t*t
		if not stone:
			# 丛缘稀疏，林内有小片更新和幼树，避免按矩形等密度填满。
			across *= sqrt(maxf(0.0,1.0-t*t))
		var p := center+span*(along*t+along.orthogonal()*across)
		if stone:
			p = center+span*(along*t+fall*(across*0.27+(0.47 if j>=4 else 0.0)))
		if p.x<0.0 or p.x>=SIZE or p.y<0.0 or p.y>=SIZE:
			continue
		var loc := surface(p.x,p.y)
		var slope := Vector2(loc.y,loc.z).length()
		if (stone and slope<0.165) or (not stone and slope>0.82):
			continue
		var ll := _ll(p)
		if excluded(ll,loc.x,TG.RiverSurface.profile(ll.x,ll.y)):
			continue
		if stone:
			var large := j<4
			var r := size*(_rng.randf_range(3.2,8.9) if large else _rng.randf_range(0.48,2.2))
			var axis := Vector3(along.x,0,along.y).normalized()
			if axis.is_zero_approx():
				continue
			var up := Vector3(-loc.y*0.62,1.0,-loc.z*0.62).normalized()
			var forward := axis.cross(up).normalized()
			var frame := Basis(up.cross(forward),up,forward).rotated(up,_rng.randf_range(-0.34,0.34))
			var scale := Vector3(r*_rng.randf_range(1.24,2.02),r*_rng.randf_range(0.68,1.22),r*0.95)
			frame = frame.scaled_local(scale)
			var warm := _rng.randf_range(0.8,1.15)
			var shape := kind if j==0 else ROCK+posmod(kind-ROCK+j,6)
			_put(shape if large else ROCK+7,p,loc.x-r*(0.17 if large else 0.16),frame,Color(warm,warm*0.97,warm*0.91))
		else:
			var scale := size*_rng.randf_range(0.62,1.36)
			if shrub:
				scale *= 0.58+0.37*(1.0-absf(t))
			else:
				scale *= (0.57 if _rng.randf()<0.18 else 1.09)
			var broad := _rng.randf_range(0.87,1.25)*scale
			var frame := Basis(Vector3.UP,_rng.randf()*TAU).scaled_local(Vector3(broad,scale,broad))
			var tint := _rng.randf_range(0.83,1.17)
			_put(kind,p,loc.x-0.14*scale,frame,Color(tint*_rng.randf_range(0.88,1.13),tint,tint*_rng.randf_range(0.79,1.08)))


func generate(key: Vector2i,origin: Vector2,heights: PackedFloat32Array) -> Dictionary:
	_hs = heights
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
				var variant := 4 if lf==18 or _rng.randf()<0.22 else (0 if _rng.randf()<0.55 else 2)
				_clump(center,s,ROCK+variant,_rng.randi_range(5,11),_rng.randf_range(9,25),salt+73)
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
	return _batches
