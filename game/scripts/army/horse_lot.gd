extends Node3D
## 马籍号是唯一身份。牵到厩前、行至城外、骑乘、留在队尾都移动同一个节点。
const Horse := preload("res://action/scripts/horse.gd")
const HORSE := preload("res://action/scenes/horse.tscn")
const Stables := preload("res://scripts/settlements/stables.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
const Column := preload("res://scripts/army/field_column.gd")
const Street := preload("res://scripts/settlements/recruit_street.gd")
var horses := {}
var departing := {}
var offered := {}
var _world: Node
var _game: Campaign
var _hero: CharacterBody3D
var _column: Column
var _street: Street
var _last := Vector2.INF
var _on_horse := ""
var _ledger: Stables


func setup(world: Node) -> void:
	_world = world
	_hero = world.player
	_game = world.campaign
	_column = world.field_column
	_street = world.recruit_street
	_ledger = _game.stables
	var riding := world.get_node_or_null("Horse") as Horse
	if riding:
		riding.horse_id = _ledger.selected
		riding.set_meta("mount_title",_title(_ledger.selected))
		horses[_ledger.selected] = riding
	sync_armor()


func sync_armor() -> void:
	for ref: String in horses:
		var h: Horse = horses[ref]
		var next := _game.stables.barding(ref,_game.gear)
		if h._barding_id!=next:
			h.apply_barding(next)


func _title(ref: String) -> String:
	var item: String = _ledger.records.get(ref,{}).get("item","")
	return _game.market.animals.get(item,{}).get("name","坐骑")


func _spawn(ref: String, pos: Vector2) -> Horse:
	if horses.has(ref):
		return horses[ref]
	var h := HORSE.instantiate() as Horse
	h.horse_id = ref
	h.set_meta("mount_title",_title(ref))
	h.name = "RiderHorse_"+ref
	add_child(h)
	h.safe_margin = .05
	h.floor_snap_length = .4
	h.global_position = _ground(pos)
	var armor := _ledger.barding(ref,_game.gear)
	if armor!="":
		h.apply_barding(armor)
	horses[ref] = h
	return h


func _ground(at: Vector2) -> Vector3:
	return Vector3(at.x,_world._column_ground(at.x,at.y)+.055,at.y)


static func _xz(p: Vector3) -> Vector2:
	return Vector2(p.x,p.z)


func _stall() -> Dictionary:
	for shop: Dictionary in _street.place.get("shops",[]):
		if shop.get("role","")=="stable":
			return shop
	return {}


func _gate() -> Vector2:
	var town := _street.place
	var d := 64.0 if town.kind=="县治" else float(town.half)+35.0
	return _xz(town.center)+Vector2(7.2 if town.kind=="县治" or town.half>=1200 else 35.,d)


func _dispatch(ref: String, delay: float, from_stall := true) -> void:
	var seller := _stall()
	var place := _street.place
	if seller.is_empty() or not _ledger.available(ref) or ref==_ledger.selected:
		return
	var at := _xz(seller.at)+Vector2(-1.55,2.38)
	var horse := _spawn(ref,at)
	if horse.has_rider:
		return
	if not from_stall:
		at = _xz(horse.global_position)
	horse.lead_to(_ground(at),Vector2.DOWN,0.,0.)
	var center := _xz(place.center)
	var lane := 1.65 if place.kind=="县治" else 3.5
	var route := PackedVector2Array([Vector2(center.x+lane,at.y)])
	# 和新兵共用南门、瓮城拐点，末段沿门外排开，不穿墙去追玩家。
	var half := float(place.half)
	if place.kind=="县治" or half>=1200.:
		route.append(center+Vector2(lane,half+(10. if place.kind=="县治" else 29.)))
	else:
		route.append(center+Vector2(lane,half-20.))
		route.append(center+Vector2(0.,half))
		route.append(center+Vector2(0.,half+27.))
		route.append(center+Vector2(28.,half+27.))
	route.append(_gate())
	departing[ref] = {"city":place.id,"at":at,"path":route,"step":0,"delay":delay}


func send(refs: Array) -> void:
	var wait := 0.
	for ref: String in refs:
		if _ledger.available(ref) and _ledger.records[ref].city==_street.place.get("id",""):
			_dispatch(ref,wait)
			wait += 1.8


func claimable(city: String) -> Array:
	var available := _ledger.pending(city)
	for id: String in _ledger.records:
		var row: Dictionary = _ledger.records[id]
		if row.ticket or row.city!=city or offered.has(id) or id==_ledger.selected:
			continue
		if horses.has(id) and horses[id].has_rider:
			continue
		available.append(id)
	return available


## 马券只用于标记原厩。领来试骑时从队列与出城路线同时撤下，不能产生第二匹。
func lead_out(city: String, ref: String, stall: Dictionary) -> Dictionary:
	if not _street.inside() or _street.place.id!=city or _game.active_battle or ref not in claimable(city) \
			or stall.get("role")!="stable" or not _street.place.shops.any(func(s):return s.ref==stall.get("ref","")):
		return {"ok":false,"message":"这匹马已经领出或不在本厩。"}
	if _ledger.records[ref].ticket and not _game.redeem_horse(city,ref).ok:
		return {"ok":false,"message":"马籍已经更改。"}
	departing.erase(ref)
	var at := _xz(stall.at)
	var side := _xz(stall.facing).normalized()
	var along := Vector2(side.y,-side.x)
	var pick := at+side*1.72+along*2.52
	for n in 8:
		var candidate := at+side*(1.7+floori(n*.5)*1.7)+along*(2.45 if n%2==0 else -2.45)
		var free := candidate.distance_to(_xz(_hero.global_position))>1.75
		for other: String in horses:
			if other!=ref and _xz(horses[other].global_position).distance_to(candidate)<2.05:
				free = false
		if free:
			pick = candidate
			break
	var horse := _spawn(ref,pick)
	horse.show()
	horse.collision_layer = 1
	horse.process_mode = Node.PROCESS_MODE_INHERIT
	horse.lead_to(_ground(pick),along,0.,0.)
	offered[ref] = {"at":pick,"city":city}
	_game.revision += 1
	return {"ok":true,"message":"已牵到厩前，可以直接上马。离开后，没骑走的马会自行归队。"}


func mounted(h: Horse) -> void:
	var ref := h.horse_id
	if not horses.has(ref) or horses[ref]!=h:
		return
	departing.erase(ref)
	offered.erase(ref)
	h.release_lead()
	_on_horse = ref
	if _ledger.select(ref,_game.gear):
		_game.revision += 1
		sync_armor()


func _walk_out(ref: String, dt: float, here: Vector2) -> void:
	var entry: Dictionary = departing[ref]
	if _street.place.get("id","")!=entry.city:
		departing.erase(ref)
		return
	var h: Horse = horses[ref]
	h.process_mode = Node.PROCESS_MODE_INHERIT
	var route: PackedVector2Array = entry.path
	var old: Vector2 = entry.at
	if entry.delay>0.:
		entry.delay -= dt
		# 分批出厩，等候中的后马不与前马叠放。
		if h.visible:
			h.hide()
			h.collision_layer = 0
		return
	if not h.visible:
		h.show()
		h.collision_layer = 1
	var left := dt*(1.95 if here.distance_to(old)<16. else 4.65)
	while left>0. and entry.step<route.size():
		var goal := route[entry.step]
		var d: float = entry.at.distance_to(goal)
		entry.at = entry.at.move_toward(goal,left)
		left = maxf(0.,left-d)
		if d<=.0001 or entry.at.is_equal_approx(goal):
			entry.step += 1
	var change: Vector2 = entry.at-old
	h.lead_to(_ground(entry.at),change.normalized(),change.length()/maxf(dt,.0001),dt)
	if entry.step>=route.size():
		departing.erase(ref)


func tick(dt: float) -> void:
	if not is_instance_valid(_column) or _world._traveling or _world.boot_layer!=null:
		return
	if _game.stables!=_ledger:
		_reconcile()
	if _ledger.records.is_empty():
		return
	if _game.armies.has_companions() and not _ledger.pending().is_empty():
		var ids := _ledger.join_column()
		_game.revision += 1
		send(ids)
	var here := _xz(_hero.global_position)
	var jumped := _last.is_finite() and here.distance_to(_last)>120.
	_last = here
	if _hero.riding and is_instance_valid(_hero.mount_horse):
		if _on_horse!=_hero.mount_horse.horse_id:
			mounted(_hero.mount_horse)
	else:
		_on_horse = ""
	var n := 0
	for ref: String in [Stables.BASE]+_ledger.records.keys():
		if not _ledger.available(ref) or ref==_ledger.selected:
			continue
		if offered.has(ref):
			var offer: Dictionary = offered[ref]
			if _street.inside() and offer.city==_street.place.id and here.distance_to(offer.at)<30.:
				continue
			offered.erase(ref)
			if offer.city==_street.place.get("id",""):
				_dispatch(ref,0.,false)
		if departing.has(ref):
			_walk_out(ref,dt,here)
			continue
		if not _column._head.is_finite():
			continue
		var tr := _column.frame(floori(n/3.)*3.6+1.)
		var goal := tr.origin+tr.x*(4.6+2.1*(n%3))
		n += 1
		if here.distance_squared_to(goal)>155.*155.:
			if horses.has(ref):
				var far: Horse = horses[ref]
				if not far.has_rider:
					far.visible = false
					far.collision_layer = 0
					far.process_mode = Node.PROCESS_MODE_DISABLED
			continue
		var h := _spawn(ref,goal)
		if h.has_rider:
			continue
		var at := _xz(h.global_position)
		var was_far := not h.visible
		h.visible = true
		h.collision_layer = 1
		h.process_mode = Node.PROCESS_MODE_INHERIT
		var snap := jumped or was_far or at.distance_to(goal)>90.0
		var point := goal if snap else at.move_toward(goal,dt*clampf(_column._speed+at.distance_to(goal),2.,17.))
		var delta := point-at
		var dir := delta.normalized() if delta.length_squared()>.000001 else tr.y
		h.lead_to(_ground(point),dir,0. if snap else delta.length()/maxf(.0001,dt),dt)


func _reconcile() -> void:
	_ledger = _game.stables
	departing.clear()
	offered.clear()
	for id: String in horses.keys():
		if not _ledger.available(id):
			var h: Horse = horses[id]
			if not h.has_rider:
				h.queue_free()
				horses.erase(id)
	sync_armor()
