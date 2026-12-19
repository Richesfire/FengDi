extends RefCounted
## 地块内的小地形。用球面位置在同一组米制波长上采样，绝不按地块重置种子。
const Grid := preload("res://scripts/terrain/terrain_grid.gd")
const F := Grid.FINE
const G := Grid.DENSE
const STEP := Grid.TILE_M/(G-1)
const RADIUS := 6371000.0


static func refine(base: Array, origin: Vector2, key: Vector2i, dry: PackedFloat32Array) -> Array:
	var heights: PackedFloat32Array = base[0]
	var colors: PackedColorArray = base[1]
	var banks: PackedFloat32Array = base[2]
	var surface := PackedFloat32Array()
	var coat := PackedColorArray()
	var shore := PackedFloat32Array()
	surface.resize(G*G)
	coat.resize(G*G)
	shore.resize(G*G)
	var noise := FastNoiseLite.new()
	noise.seed = 27139
	noise.frequency = 1.0
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	# 经线三角函数只算一行，纬线函数只算一列。
	var ring := PackedVector2Array()
	var east := 111320.0*maxf(.001,cos(deg_to_rad(origin.y)))
	for i in G:
		var lon := deg_to_rad(origin.x+(key.x*Grid.TILE_M+i*STEP)/east)
		ring.append(Vector2(cos(lon),sin(lon)))
	for j in G:
		var lat := deg_to_rad(origin.y-(key.y*Grid.TILE_M+j*STEP)/110540.0)
		var radius := RADIUS*cos(lat)
		var north := RADIUS*sin(lat)
		var row := mini(j>>1,F-2)*F
		var v := 1.0 if j==G-1 else float(j&1)*.5
		var fade_z := smoothstep(0.0,3.0,mini(j,G-1-j))
		for i in G:
			var a := row+mini(i>>1,F-2)
			var u := 1.0 if i==G-1 else float(i&1)*.5
			var n := j*G+i
			var b := a+1
			var c := a+F
			var d := c+1
			var h := lerpf(lerpf(heights[a],heights[b],u),lerpf(heights[c],heights[d],u),v)
			var wet := lerpf(lerpf(banks[a],banks[b],u),lerpf(banks[c],banks[d],u),v)
			shore[n] = wet
			coat[n] = colors[a].lerp(colors[b],u).lerp(colors[c].lerp(colors[d],u),v)
			# 编号不能跨类别做线性插值。混合区域由网格三角形的重心权重描述。
			coat[n].a = colors[(j>>1)*F+(i>>1)].a
			var strength := lerpf(lerpf(dry[a],dry[b],u),lerpf(dry[c],dry[d],u),v)
			strength *= fade_z*smoothstep(0.0,3.0,mini(i,G-1-i))*(1.0-smoothstep(.08,.48,wet))
			if strength>0.0:
				var p := Vector3(ring[i].x*radius,ring[i].y*radius,north)
				var fold := noise.get_noise_3dv(p/121.0)
				var ripple := noise.get_noise_3dv(p/54.0+Vector3(47,165,29))
				var meadow := noise.get_noise_3dv(p/418.0+Vector3(13,73,96))
				# 弯曲浅槽及两侧稍隆起的土肩，随草甸疏密变化，避免均匀的小土包。
				var groove := 1.0-smoothstep(0.0,.24,absf(fold+.24*ripple+.42*meadow))
				var detail := .76*fold+.24*ripple+.34*(.28-groove)
				h += detail*(.57+.68*smoothstep(-.51,.49,meadow))*strength
			surface[n] = h
	return [surface,coat,shore,base[3]]
