extends SceneTree
## godot --headless --path game --script res://tests/stream/world_relief_test.gd
## 直接查正式底图、区域栅格、城台和河网。全程不建窗口，不写入存档或生成数据。
const Terrain := preload("res://scripts/terrain/terrain_gen.gd")
const Rivers := preload("res://scripts/terrain/river_surface.gd")
const Grid := preload("res://scripts/terrain/terrain_grid.gd")
const Stream := preload("res://scripts/terrain/tile_stream.gd")
const Relief := preload("res://scripts/terrain/world_relief.gd")
const FINE := Grid.TILE_M / float(Grid.FINE-1)
const COARSE := Grid.TILE_M / float(Grid.COARSE-1)
const SPACINGS := [0.0,FINE,COARSE,250.0,1000.0]
const SITES := {
	"秦岭":Vector2(108.6218,33.9733), "太行":Vector2(113.61,36.166),
	"阿尔卑斯":Vector2(8.096,46.52), "安第斯":Vector2(-72.883,-13.248),
	"桂北峰林":Vector2(110.479,24.89), "撒哈拉":Vector2(7.765,27.673),
	"北美草原":Vector2(-101.92,44.816), "阿拉斯加":Vector2(-150.903,63.39),
}
var _checks := 0
var _errors := 0


func _check(ok: bool, detail: String) -> void:
	_checks += 1
	if not ok:
		_errors += 1
		if _errors<=40:
			print("[全球地貌] FAIL ",detail)


func _metres(laty: float) -> float:
	return 111320.0*cos(deg_to_rad(laty))


func _spacing(lon: float, lat: float, site: String) -> void:
	var raw := Terrain.height_ll_base(lon,lat,0)
	var bed := Terrain.height_ll(lon,lat,0)
	_check(is_finite(raw) and is_finite(bed),site+" 地面和河床必须有限")
	for step: float in SPACINGS:
		_check(Terrain.height_ll_base(lon,lat,step)==raw and Terrain.height_ll(lon,lat,step)==bed,
				"%s 同一点间距 %.2f 米时高度变化" % [site,step])


func _patches() -> void:
	var forms := {}
	for label: String in SITES:
		var center: Vector2 = SITES[label]
		var metres_x := _metres(center.y)
		var area := -1
		for i in Terrain._regions.size():
			if Terrain._regions[i].weight(center.x,center.y)>.9999:
				area = i
		_check(area==["秦岭","太行"].find(label),label+" 区域覆盖不符")
		var low := INF
		var high := -INF
		var error := 0.0
		var region_difference := 0.0
		var fine_difference := 0.0
		# 每个样区一平方公里。对照使用宏观高程，排除把山体本身误算成局部细节。
		for j in range(-8,9):
			for i in range(-8,9):
				var x := center.x+i*COARSE/metres_x
				var y := center.y+j*COARSE/110540.0
				var m := Terrain.macro_height(x,y)
				var h := Terrain.height_ll_base(x,y,COARSE)
				var d := Terrain.relief_at(x,y)
				forms[Terrain.landform_kind(x,y,m)] = true
				error = maxf(error,absf((h-m)-d))
				region_difference = maxf(region_difference,absf(Terrain.base_height(x,y)-Terrain.dem_at(x,y)))
				fine_difference = maxf(fine_difference,absf(h-Terrain.height_ll_base(x,y,FINE)))
				low = minf(low,d)
				high = maxf(high,d)
		_check(is_finite(high-low) and high-low>1.0,label+" 缺少近场起伏")
		_check(error<.001,"%s 全球细节没有原幅加入自然地面，最大误差 %.6fm" % [label,error])
		_check(region_difference>1.0 if area>=0 else region_difference==0.0,label+" 区域栅格没有按覆盖范围生效")
		_check(fine_difference==0.0,label+" 粗细两级重合采样点的地面不一致")
		_spacing(center.x,center.y,label)
		print("[样区] %s 细节极差 %.2fm，区域底图最大改变量 %.2fm" % [label,high-low,region_difference])
	_check(forms.size()>=5 and forms.has(Terrain.LF_KARST) and forms.has(Terrain.LF_DUNE),"应覆盖峰林、沙丘等多种真实地貌 "+str(forms.keys()))


func _fingerprint() -> PackedFloat64Array:
	var values := PackedFloat64Array()
	for point: Vector2 in SITES.values():
		values.append(Terrain.relief_at(point.x,point.y))
		values.append(Terrain.height_ll_base(point.x,point.y,FINE))
		values.append(Terrain.height_ll(point.x,point.y,COARSE))
	return values


func _repeatability() -> void:
	var initial := _fingerprint()
	var worker := Thread.new()
	if worker.start(_fingerprint)==OK:
		var threaded: PackedFloat64Array = worker.wait_to_finish()
		_check(initial==threaded,"地块线程冷缓存与主线程高度不一致")
	else:
		_check(false,"不能启动地块采样线程")
	# 只在本次独立测试进程内暂时撤下区域底图，清空控制点缓存再反向访问。
	var regions := Terrain._regions.duplicate()
	Terrain._regions.clear()
	Terrain._tl("relief").clear()
	Terrain._tl("lf").clear()
	var sites := SITES.values()
	for i in range(sites.size()-1,-1,-1):
		var point: Vector2 = sites[i]
		_check(Terrain.relief_at(point.x,point.y)==initial[3*i],"区域数据改变了全球细节相位 "+str(point))
	Terrain._regions.assign(regions)
	_check(initial==_fingerprint(),"恢复区域底图后，同一坐标的高度受访问顺序影响")


func _shared_edges() -> void:
	# 走正式的地块生成流程。粗细共享点逐位相等，细边的奇数点须落在粗边直线上。
	var stream := Stream.new()
	for origin: Vector2 in [SITES["秦岭"],SITES["撒哈拉"],Vector2(180.0,68.125)]:
		var fine := stream._compute(Vector2i.ZERO,Grid.FINE,origin)
		var coarse := stream._compute(Vector2i.ZERO,Grid.COARSE,origin)
		var reduced := Grid.coarse_copy(fine[0],fine[1],fine[2])
		_check(reduced[0]==coarse[0] and reduced[1]==coarse[1] and reduced[2]==coarse[2],
				"同一点粗细地表、材质或河岸不一致 "+str(origin))
		var tiles := {Vector2i.ZERO:fine[0]}
		for offset: Vector2i in [Vector2i.LEFT,Vector2i.UP]:
			var neighbor := stream._compute(offset,Grid.COARSE,origin)
			tiles[offset] = neighbor[0]
			var side := 0 if offset==Vector2i.LEFT else 2
			for i in Grid.COARSE:
				var a := Grid.edge_index(side,i*2,Grid.FINE)
				var b := Grid.edge_index(side+1,i,Grid.COARSE)
				_check(fine[0][a]==neighbor[0][b] and fine[1][a]==neighbor[1][b] and fine[2][a]==neighbor[2][b],
						"%s 第 %d 个跨块共享点地表或着色有差异" % [origin,i])
				_check(fine[3][side*Grid.COARSE+i]==neighbor[3][(side+1)*Grid.COARSE+i],
						"%s 第 %d 个跨块共享点法线不一致" % [origin,i])
		var seams := Grid.inspect(tiles)
		_check(seams.mixed==2 and seams.peak<.001,"两条混合精度地块边 "+str(seams))
		print("[地块] ",origin," 两条粗细边最大高差 ",seams.peak,"m")
	stream.free()


func _control_edges() -> void:
	# 跨 0.005° 配方控制格和东西南北的区域栅格边界，邻点距离均为 10 厘米。
	var density := float(Terrain.CONTROL_DENSITY)
	var points := []
	var mixed := 0
	for center: Vector2 in SITES.values():
		for i in range(-3,4):
			var x := (roundf(center.x*density)+i)/density
			var y := (roundf(center.y*density)-i)/density
			points.append([x,y+.37/density])
			points.append([x+.63/density,y])
			var k := Terrain.landform_kind(x,y,Terrain.dem_at(x,y))
			if k!=Terrain.landform_kind(x+1.0/density,y,Terrain.dem_at(x+1.0/density,y)):
				# 最近邻地貌编号恰好在半格处切换，混合后的高度不能跟着突变。
				points.append([x+.5/density,y])
				mixed += 1
	for region in Terrain._regions:
		for t: float in [.21,.45,.73]:
			for x: float in [region.west,region.east]:
				points.append([x,lerpf(region.south,region.north,t)])
			for y: float in [region.south,region.north]:
				points.append([lerpf(region.west,region.east,t),y])
	var peak := 0.0
	for point: Array in points:
		var x: float = point[0]
		var y: float = point[1]
		for direction: Vector2 in [Vector2.RIGHT,Vector2.UP]:
			var dx := direction.x*.05/_metres(y)
			var dy := direction.y*.05/110540.0
			var detail := absf(Terrain.relief_at(x-dx,y-dy)-Terrain.relief_at(x+dx,y+dy))
			var ground := absf(Terrain.height_ll_base(x-dx,y-dy,FINE)-Terrain.height_ll_base(x+dx,y+dy,COARSE))
			peak = maxf(peak,maxf(detail,ground))
			_check(maxf(detail,ground)<.50,"%.6f°, %.6f° 跨格细节差 %.4fm，地表差 %.4fm" % [x,y,detail,ground])
	_check(mixed>0,"应跨越至少一处地貌配方变化")
	print("[跨格] ",points.size()," 处，含 ",mixed," 处地貌交界，10 厘米内最大高差 ",peak,"m")


func _settlements() -> void:
	Terrain._ensure_grade()
	var examined := {}
	for row: Dictionary in Terrain._grade:
		var label := ""
		if row.half==1500.0:
			label = "咸阳"
		elif absf(row.lon-112.86)<.02 and absf(row.lat-35.83)<.02:
			label = "光狼城"
		elif absf(row.lon-12.50)<.02 and absf(row.lat-41.89)<.02:
			label = "罗马"
		else:
			continue
		examined[label] = true
		var x: float = row.lon
		var y: float = row.lat
		var flat: float = row.half+80.0
		var end: float = flat+row.blend
		var target := Terrain.settlement_blend(x,y).y
		_spacing(x,y,label)
		_check(absf(Terrain.carved_height(x,y,Vector3(0,100,target-25.0))-target)<.001,label+" 城内不应被河槽挖穿")
		var peak := 0.0
		for direction: Vector2 in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN,Vector2.ONE]:
			var dx := direction.x/_metres(y)
			var dy := direction.y/110540.0
			for r: float in [0.0,flat-1.0,flat,flat+row.blend*.5,end-79.99,end,end+1.0]:
				var lon := x+dx*r
				var lat := y+dy*r
				var weight := Terrain.settlement_blend(lon,lat).x
				var expected := 1.0-smoothstep(flat,end,r)
				_check(absf(weight-expected)<.00001,"%s 距中心 %.2fm，城台权重 %.5f，应为 %.5f" % [label,r,weight,expected])
				if r<=flat:
					var h := Terrain.height_ll_base(lon,lat,FINE)
					_check(absf(h-target)<.001,"%s 城内及墙角未压平 %.3fm" % [label,h-target])
			# 城台与外坡的分界、旧网格提前截断处、过渡结束处。两侧各取 1 厘米。
			for edge: float in [flat,end-80.0,end]:
				var a := Terrain.height_ll_base(x+dx*(edge-.01),y+dy*(edge-.01),FINE)
				var b := Terrain.height_ll_base(x+dx*(edge+.01),y+dy*(edge+.01),COARSE)
				peak = maxf(peak,absf(a-b))
				_check(absf(a-b)<.10,"%s %.1fm 边界 %s 高差 %.4fm" % [label,edge,direction,a-b])
		print("[城台] ",label," 2 厘米跨界最大高差 ",peak,"m")
	_check(examined.size()==3,"应检查咸阳、普通都城与山地城 "+str(examined.keys()))
	# 手工城用圆形保护区。即使叠着方形城台，城墙外缘也不应被局部细节抬高。
	var valid := 0
	for city: Dictionary in Terrain._cities:
		var x: float = city.lon
		var y: float = city.lat
		for direction: Vector2 in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:
			var lon: float = x+direction.x*city.radius*1000.0/_metres(y)
			var lat: float = y+direction.y*city.radius*1000.0/110540.0
			if Terrain.settlement_blend(lon,lat).x>0:
				continue
			var h := Terrain.height_ll(lon,lat,COARSE)
			_check(absf(h-city.height)<.001,"%s 手工城墙缘被地形或河床覆盖，差 %.4fm" % [city.name,h-city.height])
			valid += 1
	_check(valid>=12,"应覆盖多座手工城市的城墙外缘")


func _shoreline() -> void:
	# 一条真实海陆剖面。用宏观地势找零高程，避免将某一版 DEM 的海岸坐标写死。
	var sea := -122.60
	var land := -122.43
	var lat := 37.72
	_check(Terrain.macro_height(sea,lat)<0 and Terrain.macro_height(land,lat)>12,"海岸样区需要有浅海和陆地")
	for i in 32:
		var x := (sea+land)*.5
		if Terrain.macro_height(x,lat)>0:
			land = x
		else:
			sea = x
	var coast := (sea+land)*.5
	var low := 0
	var wet := 0
	for i in range(-128,129):
		var x := coast+FINE*i/_metres(lat)
		var h := Terrain.macro_height(x,lat)
		var detailed := Terrain.height_ll_base(x,lat,FINE)
		if h<=0.0:
			_check(detailed==h,"海底受陆地细节抬升 "+str(x))
			wet += 1
		elif h<12.0:
			_check(detailed>0.0 and absf(detailed-h)<=absf(Terrain.relief_at(x,lat))*smoothstep(0.0,12.0,h)+.001,
					"近岸置换破坏水线 "+str(x))
			low += 1
	_check(low>=3 and wet>=3,"海岸线两侧需要有效剖面样本")
	var x := 89.27
	var y := 42.64
	var basin := Terrain.macro_height(x,y)
	var detail := Terrain.relief_at(x,y)
	_check(basin<0 and absf(detail)>.01 and absf(Terrain.height_ll_base(x,y,FINE)-basin-detail)<.001,
			"吐鲁番低于海平面的盆地应保留全球地貌")
	print("[水线] 浅海 ",wet," 点，近岸 ",low," 点，吐鲁番盆地 ",basin,"m")


func _poles() -> void:
	for lat: float in [-89.75,-85.25,-77.0,-13.0,0.0,65.0,68.125,71.25,83.5,89.75]:
		var offset := .05/_metres(lat)
		var a := Terrain.relief_at(180.0-offset,lat)
		var b := Terrain.relief_at(-180.0+offset,lat)
		var h0 := Terrain.height_ll_base(180.0-offset,lat,FINE)
		var h1 := Terrain.height_ll_base(-180.0+offset,lat,COARSE)
		_check(absf(a-b)<.50 and absf(h0-h1)<.50,"跨日期线 %.3f°，10 厘米内细节变化 %.5fm，地表变化 %.5fm" % [lat,b-a,h1-h0])
		for lon: float in [-180.0,-179.96875,179.96875]:
			var wrapped := lon+360.0 if lon<0 else lon-360.0
			_check(absf(Terrain.dem_at(lon,lat)-Terrain.dem_at(wrapped,lat))<.00001,"底图经度周期 "+str(lat))
			_check(absf(Terrain.relief_at(lon,lat)-Terrain.relief_at(wrapped,lat))<.001,"地貌经度周期 "+str(lat))
			_check(absf(Terrain.height_ll(lon,lat,0)-Terrain.height_ll(wrapped,lat,COARSE))<.001,"地表经度周期 "+str(lat))
		_spacing(-180.0,lat,"日期线 "+str(lat))
	for pole: float in [-90.0,90.0]:
		var ref := Terrain.relief_at(0.0,pole)
		var ground := Terrain.height_ll_base(0.0,pole,0)
		for lon: int in [-180,-100,-60,45,90,135,180]:
			var d := Terrain.relief_at(lon,pole)
			var h := Terrain.height_ll_base(lon,pole,COARSE)
			_check(absf(d-ref)<.001 and absf(h-ground)<.001,"同一极点 %d° / %d° 细节差 %.5fm，地表差 %.5fm" % [lon,pole,d-ref,h-ground])
			var near := pole-signf(pole)*.5/110540.0
			_check(absf(Terrain.height_ll_base(lon,near,FINE)-ground)<.75,"离极点半米时地面突变 %d° / %d°" % [lon,pole])


func _rivers() -> void:
	for center: Vector2 in [Vector2(109.21,34.32),Vector2(114.0,36.25),Vector2(-90.1,38.65)]:
		var beds := 0
		var banks := 0
		for segment: PackedFloat32Array in Rivers.nearby_segments(center,Vector2(.20,.20)):
			var x := (segment[0]+segment[2])*.5
			var y := (segment[1]+segment[3])*.5
			if absf(x-center.x)>.20 or absf(y-center.y)>.20:
				continue
			if Terrain.in_town(x,y) or Terrain.in_settlement(x,y) or Terrain.city_blend(x,y).x>0:
				continue
			var rp := Rivers.profile(x,y)
			_check(rp.x<.01 and rp.y>0 and rp.z> -900,"河网中点没有落在真实河道 "+str(Vector2(x,y)))
			var h := Terrain.height_ll(x,y,COARSE)
			_check(absf(rp.z-h-clampf(rp.y/35.0,2.0,8.0))<.001,"河心未按水位压低或被重复挖槽 "+str(Vector2(x,y)))
			_check(h==Terrain.carved_height(x,y,rp),"复用河道剖面和直接查询高度不同")
			_spacing(x,y,"河床 "+str(Vector2(x,y)))
			beds += 1
			# 沿真实河段法线走到渲染水面的外缘。汇流口另一支流可能仍覆盖这一侧。
			var normal := Vector2((segment[2]-segment[0])*_metres(y),(segment[3]-segment[1])*110540.0).orthogonal().normalized()
			for side: int in [-1,1]:
				var distance := Rivers.render_half(rp.y)*side
				var bx := x+normal.x*distance/_metres(y)
				var by := y+normal.y*distance/110540.0
				var bank := Rivers.profile(bx,by)
				if bank.y<=0 or bank.x<Rivers.render_half(bank.y)-1.0 or Terrain.in_town(bx,by) or Terrain.in_settlement(bx,by) or Terrain.city_blend(bx,by).x>0:
					continue
				_check(Terrain.height_ll(bx,by,FINE)>bank.z,"河面外缘没有埋入岸坡 "+str(Vector2(bx,by)))
				banks += 1
			if beds>=8 and banks>=4:
				break
		_check(beds>=8 and banks>=4,"河床及岸坡样本不足 "+str(center))
		print("[河网] ",center," 实测河床 ",beds," 处，岸坡 ",banks," 处")


func _initialize() -> void:
	Terrain.ensure_loaded()
	Terrain.prepare_relief()
	Rivers.ensure_loaded()
	_check(Terrain._relief is Relief and not Terrain._dem.is_empty(),"真实世界底图和地貌场加载")
	_check(Terrain._regions.size()==2,"关中和太行两张实测栅格必须同时加载")
	_patches()
	_repeatability()
	_control_edges()
	_shared_edges()
	_rivers()
	_shoreline()
	_settlements()
	_poles()
	print("[全球地貌] 核对 ",_checks," 项，失败 ",_errors)
	quit(0 if _errors==0 else 1)
