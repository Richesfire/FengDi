extends RefCounted
## 仅读取主世界已有状态。地形只在落地、换区或离开上次采样点后查询。
const Terrain := preload("res://scripts/terrain/terrain_gen.gd")
const Rivers := preload("res://scripts/terrain/river_surface.gd")
const LARGE_BATTLE := 32
var _last_report := {}
var _last_point := Vector2.INF
var _last_ll := Vector2.INF
var _land := "plain"
var _moving := 0.0
var _halt := 0.0


static func landscape(kind: int, water: Vector3) -> String:
	if water.y > 0.0 and water.z > -900.0 and water.x <= Rivers.render_half(water.y) + 120.0:
		return "river"
	if kind in [Terrain.LF_FOREST, Terrain.LF_TAIGA]:
		return "forest"
	if kind in [Terrain.LF_MOUNTAIN, Terrain.LF_PLATEAU, Terrain.LF_GLACIAL] \
			or (kind >= Terrain.LF_MTN_GRANITE and kind <= Terrain.LF_MTN_ICE):
		return "mountain"
	return "plain"


static func place(minute: float, town: bool, marching: bool, land: String) -> String:
	var hour := fposmod(minute, 1440.0) / 60.0
	var night := hour < 5.5 or hour >= 19.5
	if town:
		return "town_night" if night else "town"
	if night:
		return "night"
	if marching:
		return "march"
	if hour >= 17.0:
		return "dusk"
	if hour < 8.0:
		return "morning"
	return land


static func talking(world: Node) -> bool:
	if world.recruit_dialog.visible:
		return true
	if not is_instance_valid(world.journey):
		return false
	var book: Node = world.journey.book
	return book.visible and is_instance_valid(book.talk) and book.talk.visible


# 战报可能长期留在界面中；同一个结算对象只接一次。
func result(world: Node) -> String:
	if not is_instance_valid(world.wilds):
		return ""
	var report: Dictionary = world.wilds.brief.report
	if is_same(_last_report, report):
		return ""
	_last_report = report
	return str(report.get("result", ""))


func _march(world: Node, town: bool, dt: float) -> bool:
	var point := Vector2(world.player.global_position.x, world.player.global_position.z)
	var distance := point.distance_to(_last_point)
	_last_point = point
	var following: bool = not town and is_instance_valid(world.field_column) and not world.field_column.waiting
	if following:
		following = world.armies.soldier_count() - world.armies.wounded() > world.recruit_street.runners.size()
	if not following or distance > 50.0:
		_moving = 0.0
		_halt = 0.0
	elif not world.get_tree().paused:
		# 骑乘时角色自身的 velocity 为零，按实际水平位移判断。
		if distance > 0.65 * dt:
			_moving += dt
			_halt = 0.0
		else:
			_halt += dt
			if _halt > (25.0 if _moving >= 8.0 else 1.5):
				_moving = 0.0
	return _moving >= 8.0


func sample(world: Node, dt: float) -> String:
	if world.state == world.St.MENU:
		return "title"
	if world.defeat_screen.visible or world.player.is_defeated():
		return "down"
	if world.campaign.active_battle:
		var fight = world.campaign.battle
		var strength: int = fight.side_count(true, true) + fight.side_count(false, true)
		return "host" if strength >= LARGE_BATTLE else "skirmish"
	var street: Node = world.recruit_street
	var town: bool = is_instance_valid(street) and street.inside()
	if town and world.campaign.war != null and world.campaign.war.council.camps.has(street.place.get("id", "")):
		return "alert"
	if is_instance_valid(world.wilds):
		for id: String in world.wilds.modes:
			if world.wilds.modes[id] == "追击":
				return "alert"
	var marching := _march(world, town, dt)
	if not town:
		var ll: Vector2 = world._player_lonlat()
		if ll.distance_squared_to(_last_ll) > 0.0005 * 0.0005:
			_last_ll = ll
			_land = landscape(Terrain.landform_kind(ll.x, ll.y, 0.0), Rivers.profile(ll.x, ll.y))
	return place(world.clock_min, town, marching, _land)
