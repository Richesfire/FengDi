extends "res://scripts/items/ground_props.gd"
## 只有附近的实物占用场景节点。原地存双精度经纬度，回到此地时重新投向当前地表。
const Sounds := preload("res://action/scripts/sound_events.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
const VISIBLE_RANGE := 16.0
const MAX_SHOWN := 32
var _game: Campaign
var _terrain: Node3D
var _delay := 0.0
var _revision := -1
var _loaded: RefCounted
var _last := Vector2.INF
var _hint := ""


func setup(game: Campaign, hero: CharacterBody3D, terrain: Node3D, height: Callable) -> void:
	_game = game
	_terrain = terrain
	bind_actor(hero, height)


func _scale_x() -> float:
	return 111320.0 * cos(deg_to_rad(_terrain.center_lat))


func _longitude(point: Vector3) -> float:
	return wrapf(_terrain.center_lon + (point.x - _terrain.global_position.x) / _scale_x(), -180.0, 180.0)


func _latitude(point: Vector3) -> float:
	return _terrain.center_lat - (point.z - _terrain.global_position.z) / 110540.0


func _world_point(row: Dictionary) -> Vector2:
	return Vector2(_terrain.global_position.x + wrapf(row.lon - _terrain.center_lon, -180.0, 180.0) * _scale_x(),
			_terrain.global_position.z + (_terrain.center_lat - row.lat) * 110540.0)


## 结算时先给同批遗物留位。位置用两个独立浮点数保存，避免将大经度转为单精度后落在墙的另一侧。
func battle_sites(count: int) -> Array:
	if _loaded != _game.ground:
		_refresh()
	var reserved: Array[Vector3] = []
	var sites := []
	for i in count:
		var p := landing(reserved)
		if not p.is_finite():
			p = _hero.global_position
		reserved.append(p)
		sites.append({"lon":_longitude(p),"lat":_latitude(p)})
	return sites


func release(id: String, on_body: bool, slot := "") -> Dictionary:
	if _loaded != _game.ground:
		_refresh()
	var p := landing()
	if not p.is_finite():
		return {"ok": false, "message": "脚边没有合适的落点，请移至平地"}
	var result := _game.drop_piece(id, on_body, _longitude(p), _latitude(p), slot)
	if result.ok:
		Sounds.at(_hero, "gear", 4.0)
		_refresh()
	return result


func clear_prompt() -> void:
	if _hint != "" and is_instance_valid(_hero) and _hero.world_interact_hint == _hint:
		_hero.world_interact_hint = ""
		_hero.world_prop = null
		_hero.world_subject = ""
	_hint = ""


func reset() -> void:
	clear_prompt()
	for item: Node3D in models.values():
		item.queue_free()
	models.clear()
	_revision = -1
	_delay = 0.0
	_next = 0


func target() -> int:
	return 0 if _game.active_battle else nearest(_game.ground.pieces)


func collect(key: int) -> Dictionary:
	if key == 0 or key != target():
		return {"ok":false, "message":"再靠近一些"}
	var result := _game.collect_piece(key)
	if result.ok:
		Sounds.at(_hero, "gear", 2.0)
		clear_prompt()
		_refresh()
	return result


func tick(delta: float, allow: bool) -> void:
	if _game.ground.pieces.is_empty() and models.is_empty():
		clear_prompt()
		return
	_delay -= delta
	if _loaded != _game.ground or _revision != _game.ground.revision or _delay <= 0.0:
		_refresh()
	var key := target() if allow else 0
	if key == 0:
		clear_prompt()
		return
	var row: Dictionary = _game.ground.pieces[key]
	var title: String = _game.gear.table.get_item(row.id).name
	if Rig.Profile.capacity(row.id) > 0:
		title = "%s（余 %d 支）" % [_game.gear.display_name(row.id), row.left]
	_hint = "捡回"
	_hero.world_subject = title
	_hero.world_prop = models.get(key)
	_hero.world_interact_hint = _hint


func _refresh() -> void:
	var stock := _game.ground
	if _loaded != stock:
		reset()
	_loaded = stock
	_delay = .22
	var p := _hero.global_position
	var here := Vector2(p.x, p.z)
	if _revision == stock.revision and _last.distance_squared_to(here) < .25:
		return
	_revision = stock.revision
	_last = here
	var near := {}
	for key: int in stock.nearby(_longitude(p), _latitude(p)):
		var at := _world_point(stock.pieces[key])
		if at.distance_squared_to(here) <= VISIBLE_RANGE * VISIBLE_RANGE:
			near[key] = at
	if near.size() > MAX_SHOWN:
		var order := near.keys()
		order.sort_custom(func(a, b): return here.distance_squared_to(near[a]) < here.distance_squared_to(near[b]))
		for i in range(MAX_SHOWN, order.size()):
			near.erase(order[i])
	for key in models.keys():
		if not near.has(key):
			models[key].queue_free()
			models.erase(key)
	for key: int in near:
		display(key, stock.pieces[key].id, near[key], stock.pieces[key].left)
