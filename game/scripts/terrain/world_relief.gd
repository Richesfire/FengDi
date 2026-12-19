extends RefCounted
## 全球共用的地表细化。底图决定大势，球面坐标决定局部纹理与脊谷的相位。
## 资源装配后只读。每个线程的控制点缓存在 TerrainGen 内，绝不缓存取整后的最终高度。

const Library := preload("res://scripts/terrain/ecology/biome_library.gd")
const Forms := preload("res://scripts/terrain/landform_db.gd")
const RADIUS := 6371000.0
const PX := 64
var _tiles: Array
var _centers := PackedFloat32Array()
var _layers: Array[Vector4] = []
var _form: Array[Vector4] = []
var _noise := FastNoiseLite.new()


func setup(tiles: Array) -> void:
	_noise.seed = 53609
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 1.0
	_noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	_tiles = tiles
	for tile: PackedByteArray in tiles:
		var total := 0
		for pixel in tile:
			total += pixel
		_centers.append(float(total) / tile.size())
	for k in Forms.COUNT:
		var p := Library.profile_for(k)
		var ids: Array = p.disp_tiles
		var first := clampi(int(ids[0]),0,tiles.size()-1) if ids.size() else 0
		var next := clampi(int(ids[1]),0,tiles.size()-1) if ids.size() > 1 else first
		_layers.append(Vector4(first,next,clampf(p.disp_amp,0.0,32.0),maxf(120.0,p.disp_scale)))
		# 四个权重分别控制风成砂垄、峰林、黄土冲沟和湖沼平坦度。
		_form.append(Vector4(
			1.0 if k in [6,13,15,26] else (0.22 if k == 27 else 0.0),
			1.0 if k in [12,19] else 0.0,
			1.0 if k in [14,20,24] else 0.0,
			1.0 if k in [9,11,17,28] else 0.0))


## 每个控制点只决定配方与起伏强度。缓坡也有细节，台地不会因为海拔高而长满尖山。
func control(kind: int, east: float, west: float, north: float, south: float, center: float, breadth := 0.0) -> Vector2:
	var slope := Vector2(east-west,north-south).length()/2600.0
	var bends := (absf(east+west-2.0*center)+absf(north+south-2.0*center))/3200.0
	var rugged := 1.0-exp(-6.6*maxf(0.0,slope+0.72*bends-0.002))
	var range_strength := smoothstep(85.0,770.0,breadth)
	rugged = lerpf(rugged,1.0,range_strength*0.65)
	return Vector2(rugged,kind)


## 对每张高度图消除平均偏移。不同地貌交界只混合最终高度，绝不插值图号。
func _tile(id: int, u: float, v: float) -> float:
	var bytes: PackedByteArray = _tiles[id]
	var x := floori(u)
	var y := floori(v)
	var i := x & (PX-1)
	var j := y & (PX-1)
	var k := (i+1) & (PX-1)
	var a := j*PX
	var b := ((j+1) & (PX-1))*PX
	var top := lerpf(bytes[a+i],bytes[a+k],u-x)
	var bottom := lerpf(bytes[b+i],bytes[b+k],u-x)
	return (lerpf(top,bottom,v-y)-_centers[id])/127.5


func _plane(layer: Vector4, u: float, v: float) -> float:
	# 31.25 米的网格不能承载一格内反复翻折的细纹。两层采用不同朝向和波长。
	var step := PX / (layer.w * 4.15)
	var primary := _tile(int(layer.x),u*step,v*step)
	var secondary := _tile(int(layer.y),(0.42*u+0.56*v)*step+16.0,(0.42*v-0.56*u)*step+37.0)
	return (0.64*primary+0.36*secondary)*layer.z


func _surface(k: int, p: Vector3, weights: Vector3) -> float:
	var layer := _layers[k]
	var result := 0.0
	if weights.x > 0.0:
		result += weights.x*_plane(layer,p.y,p.z)
	if weights.y > 0.0:
		result += weights.y*_plane(layer,p.z,p.x)
	if weights.z > 0.0:
		result += weights.z*_plane(layer,p.x,p.y)
	return result


static func _slip_face(phase: float) -> float:
	return sin(phase)+0.32*sin(2.0*phase+0.74)+0.10*sin(3.0*phase+1.46)


func sample(lon: float, lat: float, a: Vector2, b: Vector2, c: Vector2, d: Vector2, u: float, v: float) -> float:
	var ka := int(a.y)
	var kb := int(b.y)
	var kc := int(c.y)
	var kd := int(d.y)
	var form := _form[ka].lerp(_form[kb],u).lerp(_form[kc].lerp(_form[kd],u),v)
	var rough := lerpf(lerpf(a.x,b.x,u),lerpf(c.x,d.x,u),v)
	var theta := 0.0 if absf(lat)>=90.0 else deg_to_rad(wrapf(lon,-180.0,180.0))
	var phi := deg_to_rad(lat)
	var axis := Vector3(cos(theta)*cos(phi),sin(theta)*cos(phi),sin(phi))
	var p := axis * RADIUS
	# 三维取样跨过日期变更线也不重置。用相同弯曲场带动支脊、沟谷和置换。
	var wx := _noise.get_noise_3dv(p/2850.0)
	var wy := _noise.get_noise_3dv(p/1950.0+Vector3(37,109,29))
	var wz := _noise.get_noise_3dv(p/1040.0+Vector3(19,7,163))
	var q := p+Vector3(wx*305.0,wy*248.0,wz*118.0)
	var divide := _noise.get_noise_3dv(q/2700.0)
	var spur := _noise.get_noise_3dv(q/1260.0+Vector3(13,107,61))
	var runnel := _noise.get_noise_3dv(q/538.0+Vector3(89,41,23))
	var grain := _noise.get_noise_3dv(q/246.0+Vector3(151,97,7))
	var spine := 0.27-absf(divide+0.27*spur+0.08*runnel)
	var valley := absf(spur+0.32*runnel+0.10*grain)-0.26
	var ribs := 0.26-absf(runnel+0.25*grain)
	# 缓坡上保留宽阔的草甸和脊间空地。长洼地沿同一条曲线弯折，谷肩逐渐抬高。
	var plain := 1.0-smoothstep(0.07,0.52,rough)
	var mountain := rough*rough
	var mass := (0.57*spine+0.40*wx+0.24*divide)*(13.5+237.0*rough+96.0*mountain)
	mass += (0.65*valley+0.35*spur)*(5.8+77.0*rough+47.0*mountain)
	mass += (ribs+0.5*grain)*(1.8+15.0*rough+7.0*mountain)
	if plain>0.0:
		var fold := _noise.get_noise_3dv(q/355.0+Vector3(51,11,79))
		var bend := runnel+0.43*spur+0.21*fold
		var swale := 1.0-smoothstep(0.0,0.23,absf(bend))
		var shoulder := smoothstep(0.10,0.32,absf(bend))*(1.0-smoothstep(0.32,0.56,absf(bend)))
		var openness := smoothstep(-0.45,0.53,wy+0.45*divide)
		var banks := (0.27-swale)*1.26+(shoulder-0.25)*0.64
		mass += (1.72*fold+1.8*runnel+0.68*grain+banks)*(0.56+0.80*openness)*plain
	# 沟壑沿连续等值线汇入谷底。平塬保留开阔塬面，山地沟壁更深。
	if form.z > 0.0:
		var trench := absf(spur+0.34*runnel+0.08*grain)
		var cut := 1.0-smoothstep(0.0,0.23,trench)
		mass += (0.34-cut)*(1.5+24.0*rough)*form.z
	if form.x > 0.0:
		# 不对称剖面。长迎风坡上叠小砂脊，背风面短而陡。
		# 两股斜交风向依地表切线长度交接，不让球面某一带正对投影而变平。
		var wind := Vector3(-0.34,0.86,0.38).normalized()
		var crosswind := Vector3(0.83,0.11,-0.57).normalized()
		var mix := smoothstep(0.57,0.91,absf(axis.dot(wind)))
		var warp := 4.5*wx+2.71*wy+0.94*wz+0.37*runnel
		var a_phase := p.dot(wind)*0.0194+warp
		var b_phase := p.dot(crosswind)*0.021+warp+spur*1.4
		var slip := lerpf(_slip_face(a_phase),_slip_face(b_phase),mix)
		var small := lerpf(sin(a_phase*1.73+1.9*spur),sin(b_phase*1.79+1.8*spur),mix)
		mass = lerpf(mass,mass*0.35+(slip*12.4+small*2.4)*(0.98+wx*0.56),form.x)
	if form.y > 0.0:
		var karst := smoothstep(-0.04,0.65,spur+0.31*runnel+0.08*grain)
		mass = lerpf(mass,mass*0.65+(karst-0.21)*(60.0+71.0*rough),form.y)
	var w := (axis.abs()-Vector3.ONE*0.46).max(Vector3.ZERO)
	w *= w
	w /= w.x+w.y+w.z
	var aa := _surface(ka,q,w)
	var ab := aa if ka==kb else _surface(kb,q,w)
	var ac := aa if ka==kc else (ab if kb==kc else _surface(kc,q,w))
	var ad := aa if ka==kd else (ab if kb==kd else (ac if kc==kd else _surface(kd,q,w)))
	var detail := lerpf(lerpf(aa,ab,u),lerpf(ac,ad,u),v)
	return (mass+detail*(0.20+rough*0.49))*(1.0-form.w*0.78)
