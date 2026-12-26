extends SceneTree
const Rivers := preload("res://scripts/terrain/river_surface.gd")
const Wake := preload("res://scripts/terrain/water_wake.gd")
const Terrain := preload("res://scripts/terrain/terrain.gd")
const Stream := preload("res://scripts/terrain/tile_stream.gd")
var errors := 0
var checks := 0

class Walker extends CharacterBody3D:
	var riding := false
	var mount_horse: Node3D

func _initialize() -> void:
	_run.call_deferred()

func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		errors += 1
		push_error(label)

func _sea(terrain: Node3D) -> void:
	for p in [Vector2(89.27,42.64),Vector2(35.5,31.5),Vector2(-116.825,36.22)]:
		_check(terrain.dem_at(p.x,p.y)<0.0 and not terrain.is_sea(p.x,p.y),"内陆洼地不能被海水淹没 "+str(p))
		_check(Stream.coast_at(p.x,p.y,terrain.dem_at(p.x,p.y))==0.,"内陆洼地保留原地貌 "+str(p))
	# 三角形大半在沙滩上，只有一点低于海平面。水线不能退到下一个完整三角形。
	terrain.center_lon = 121.409912
	terrain.center_lat = 37.61635
	var h: float = terrain.dem_at(terrain.center_lon, terrain.center_lat)
	_check(h<0.0 and h>-.5 and terrain.is_sea(terrain.center_lon,terrain.center_lat),"海滩低于零高程的半米也有水")
	_check(Stream.coast_at(terrain.center_lon,terrain.center_lat,h)==1.,"潮间带绘制湿沙")
	_check(Stream.coast_at(108.81,34.33,375.)==0.,"内陆河道没有海沙")
	var beach := PackedVector3Array([Vector3(0,h,0), Vector3(-8,.1,16), Vector3(8,.1,16)])
	var face := PackedInt32Array([0,1,2])
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_check(terrain._emit_sea(st,beach,face,Vector2.ZERO)==1,"浅滩跨岸三角形仍按实际高程裁剪")
	terrain.center_lon = 108.81041336
	terrain.center_lat = 34.33110809
	_check(terrain._emit_sea(st,beach,face,Vector2.ZERO)==0,"人工下挖的河槽不按海面处理")

func _run() -> void:
	var actor := Walker.new()
	var horse := CharacterBody3D.new()
	root.add_child(actor)
	root.add_child(horse)
	var sim := Wake.new()
	var terrain := Terrain.new()
	terrain.center_lon = 108.81041336
	terrain.center_lat = 34.33110809
	root.add_child(terrain)
	_sea(terrain)
	var water := Rivers.profile(terrain.center_lon,terrain.center_lat)
	_check(water.y>0.0 and water.z>0.0,"渭河中心线水位有效")
	var mat := sim.surface()
	_check(mat == sim.surface(),"河海共用一个材质")
	actor.position.y = water.z - 0.43
	sim.advance(terrain, actor, .16)
	for i in 14:
		actor.position.x += .72
		sim.advance(terrain, actor, .16)
	_check(sim._count>0 and sim._count<=Wake.MAX_RINGS,"步行进入浅水的涟漪有上限")
	_check((mat.get_shader_parameter("wake_area") as Vector4).w==sim._count,"实际材质收到足迹")
	var foot_power := sim._rings[sim._count-1].w
	for i in 10:
		sim.advance(terrain, actor, .16)
	_check(sim._count==0 and mat.get_shader_parameter("wake_area")==Vector4.ZERO,"停住后残波完全退去")
	actor.position.y=water.z+1.0
	actor.position.x+=1.0
	sim.advance(terrain, actor,.16)
	_check(sim._count==0,"水面上方不扰动")
	actor.position.y=water.z-2.65
	actor.position.x+=1.0
	sim.advance(terrain, actor,.16)
	_check(sim._count==0,"河床太深时不在头顶产生涟漪")
	horse.position=Vector3(0,water.z-.52,0)
	actor.position=horse.position+Vector3.UP*1.7
	actor.mount_horse=horse
	actor.riding=true
	sim.advance(terrain,actor,.16)
	_check(sim._count==0,"换乘重置落点")
	horse.position.x+=1.6
	sim.advance(terrain,actor,.16)
	_check(sim._count==1 and sim._rings[0].w>foot_power,"沿坐骑蹄下扰水，强度随速度增加")
	horse.position.x+=140.0
	sim.advance(terrain,actor,.16)
	_check(sim._count==0,"瞬移不会拖出长尾")
	horse.position.x+=1.6
	sim.advance(terrain,actor,.16)
	_check(sim._count>0,"瞬移后恢复落点")
	terrain.build_seq+=1
	sim.advance(terrain,actor,.16)
	_check(sim._count==0,"新区域不继承旧尾迹")
	horse.position.x+=1.6
	sim.advance(terrain,actor,.16)
	sim.advance(terrain,null,.16)
	_check(sim._count==0,"角色离开清空状态")
	actor.free()
	horse.free()
	terrain.free()
	print("[水纹] 核对 %d 项，失败 %d" % [checks,errors])
	quit(0 if errors==0 else 1)
