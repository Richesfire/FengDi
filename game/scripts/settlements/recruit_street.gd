extends Node3D
## 城镇中的三维候选、近身交互与出城跑动。兵源和金钱由 recruitment 管理。
const Terrain := preload("res://scripts/terrain/terrain.gd")
const Rules := preload("res://scripts/settlements/recruitment.gd")
const Actor := preload("res://scripts/settlements/recruit_actor.gd")
const Town := preload("res://scripts/settlements/recruit_town.gd")
const Cities := preload("res://scripts/settlements/city.gd")
const Outfit := preload("res://scripts/world/world_outfit.gd")
const REACH := 3.5
const SPEED := 4.8
const TIERS := ["", "一阶", "二阶", "三阶", "四阶"]
const DIRECTIONS := ["东", "东南", "南", "西南", "西", "西北", "北", "东北"]
var place := {}
var people := {}
var vendors := {}
var tracking := ""
var _service := -1
var runners: Array[Dictionary] = []
var _town: Town
var _rules: Rules
var _ground: Callable
var _tickets := []
var _elapsed := 0.0
var _last_pos := Vector3.INF
var _hero: CharacterBody3D
var _nearest := -1
var guide := ""
var _labels_enabled := true
var _label_due := 0.0


func setup(rules: Rules, hero: CharacterBody3D, ground: Callable) -> void:
	_rules = rules
	_hero = hero
	_ground = ground


func clear() -> void:
	for child in get_children():
		child.visible = false
		child.queue_free()
	people.clear()
	vendors.clear()
	tracking = ""
	_service = -1
	runners.clear()
	place = {}
	_tickets = []
	_town = null
	_nearest = -1
	guide = ""


## 仅在换区或主角实际走出一段距离后重选当前聚落。
func locate(town: Dictionary, terrain: Terrain, reset: bool) -> void:
	if reset:
		clear()
	var pos := _hero.global_position
	var selected := {}
	var distance := INF
	for city: Dictionary in Cities.platforms:
		var offset: Vector3 = pos - city.center
		var span := maxf(absf(offset.x), absf(offset.z))
		if span < city.half + 95.0 and span < distance and not city.get("routes", []).is_empty():
			selected = city
			distance = span
	if selected.is_empty() and town.get("kind") == "县治" and not town.get("id", "").is_empty():
		var xz: Vector2 = terrain.world_xz(town.lon, town.lat)
		if Vector2(pos.x, pos.z).distance_to(xz) < 240.0:
			if place.get("id") == town.id:
				return
			clear()
			_town = Town.new()
			add_child(_town)
			var center := Vector3(xz.x, _ground.call(xz.x, xz.y), xz.y)
			selected = _town.build(town, center, _ground)
	if place.get("id") == selected.get("id"):
		return
	if _town == null or selected.get("kind") != "县治":
		clear()
	place = selected
	terrain.set_town_streets(place)
	if not place.is_empty():
		sync()


func inside() -> bool:
	if place.is_empty() or not is_instance_valid(_hero):
		return false
	var delta: Vector3 = _hero.global_position - place.center
	return maxf(absf(delta.x), absf(delta.z)) <= float(place.half)


func sync() -> void:
	if place.is_empty():
		return
	_elapsed = 0.0
	_last_pos = _hero.global_position
	if _rules.regions != null:
		place.faction = _rules.regions.place(place.id).get("country", place.faction)
	_tickets = _rules.visit(place)
	_sync_shops()
	_label_due = 0.0
	var seen := {}
	var closest := INF
	guide = ""
	for ticket: Dictionary in _tickets:
		var route: PackedVector3Array = place.routes[ticket.route]
		var pos := route[0]
		var slot: int = ticket.slot
		var delta := pos - _last_pos
		var dist := Vector2(delta.x, delta.z).length()
		if dist < closest:
			closest = dist
			var direction: String = DIRECTIONS[posmod(roundi(atan2(delta.z, delta.x) * 4.0 / PI), 8)]
			guide = "%s · 募兵　%s %d 米" % [ticket.ward, direction, roundi(dist)] if dist > REACH else ""
		if dist > 105.0:
			continue
		seen[slot] = true
		if people.has(slot) and people[slot].ticket.gen != ticket.gen:
			_despawn(slot)
		if not people.has(slot):
			var actor := Actor.new()
			add_child(actor)
			actor.setup(ticket.tier, hash([place.id, slot, ticket.gen]))
			if ticket.tier > 1 and place.faction == "秦":
				Outfit.apply(actor.get_child(0), Outfit.uniform(ticket.tier), false)
			actor.global_position = pos
			actor.face_toward(route[1] - pos)
			var label := Label3D.new()
			actor.add_child(label)
			label.position.y = 2.27
			label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			label.fixed_size = true
			label.font_size = 32
			label.pixel_size = 0.00101
			label.outline_size = 8
			label.modulate = Color("f0d493")
			label.text = _caption(ticket)
			people[slot] = {"actor": actor, "label": label, "ticket": ticket, "route": route}
		var current: Dictionary = people[slot]
		current.actor.global_position.y = _ground.call(pos.x, pos.z)
		current.label.visible = _labels_enabled and dist < 36.0
	for key in people.keys():
		if not seen.has(key):
			_despawn(key)
	if not tracking.is_empty():
		var found := false
		for order: Dictionary in directory():
			if order.key == tracking:
				guide = order.title + "　" + order.bearing
				found = true
				break
		if not found:
			tracking = ""


func _sync_shops() -> void:
	var shops: Array = place.get("shops", [])
	for i in shops.size():
		var shop: Dictionary = shops[i]
		var distance := _last_pos.distance_to(shop.at)
		if distance > 78.0:
			if vendors.has(i):
				vendors[i].actor.hide()
				vendors[i].actor.queue_free()
				vendors.erase(i)
			continue
		if not vendors.has(i):
			var actor := Actor.new()
			add_child(actor)
			actor.setup(1, hash([place.id, shop.page, shop.ward]))
			actor.global_position = shop.at
			actor.face_toward(shop.facing)
			var signboard := Label3D.new()
			actor.add_child(signboard)
			signboard.position.y = 2.32
			signboard.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			signboard.fixed_size = true
			signboard.font_size = 32
			signboard.pixel_size = 0.00104
			signboard.outline_size = 9
			signboard.modulate = Color("a7cabc")
			signboard.text = shop.name
			vendors[i] = {"actor": actor, "label": signboard, "shop": shop}
		var row: Dictionary = vendors[i]
		row.actor.global_position.y = _ground.call(shop.at.x, shop.at.z)
		row.label.visible = _labels_enabled and distance < 28.0


func service() -> String:
	var best := -1
	var distance := INF
	if inside() and _nearest < 0:
		for i: int in vendors:
			var actor: Actor = vendors[i].actor
			var sq := _hero.global_position.distance_squared_to(actor.global_position)
			if sq < distance and _can_talk(actor):
				best = i
				distance = sq
	if best != _service:
		if vendors.has(_service):
			vendors[_service].label.text = vendors[_service].shop.name
		_service = best
		if best >= 0:
			vendors[best].label.text = vendors[best].shop.name + "\nF　交谈"
	if best < 0:
		return ""
	var merchant: Dictionary = vendors[best]
	merchant.actor.face_toward(_hero.global_position - merchant.actor.global_position)
	return merchant.shop.page


func directory() -> Array:
	var records := []
	for ticket: Dictionary in _tickets:
		var route: PackedVector3Array = place.routes[ticket.route]
		var item := _directions("r%d/%d" % [ticket.slot, ticket.gen], ticket.name, ticket.ward, route[0])
		item.detail = "%s　·　%d 钱" % [TIERS[ticket.tier], _rules.cost(ticket.tier)]
		item["tier"] = ticket.tier
		item["remaining"] = _rules.remaining(ticket)
		records.append(item)
	for i in place.get("shops", []).size():
		var shop: Dictionary = place.shops[i]
		var item := _directions("s%d" % i, shop.name, shop.ward, shop.at)
		item["page"] = shop.page
		item.detail = {"forge":"个人试装与军队打造", "tavern":"结识同伴", "market":"集市买卖", "post":"承接递送"}.get(shop.page, "")
		records.append(item)
	records.sort_custom(func(a, b): return a.distance < b.distance)
	return records


func _directions(key: String, title: String, ward: String, at: Vector3) -> Dictionary:
	var d := at - _hero.global_position
	var dist := Vector2(d.x, d.z).length()
	var dir: String = DIRECTIONS[posmod(roundi(atan2(d.z, d.x) * 4.0 / PI), 8)]
	return {"key":key, "title":title, "ward":ward, "distance":dist, "at":at,
			"bearing": "%s %d 米" % [dir, roundi(dist)] if dist > REACH else "已到附近 · F 交谈"}


func recruit_hint() -> String:
	if _tickets.is_empty():
		return "民坊暂时无人应募"
	if tracking != "":
		return guide
	var where := guide if guide != "" else "募兵　就在附近"
	return where + ("，下马后按 F 交谈" if _hero.get("riding") else "，走近按 F 交谈")


func show_labels(enabled: bool) -> void:
	_labels_enabled = enabled
	_label_due = 0.0
	for vendor: Dictionary in vendors.values():
		vendor.label.visible = enabled and _hero.global_position.distance_to(vendor.actor.global_position) < 28.0
	for row: Dictionary in people.values():
		row.label.visible = enabled and _hero.global_position.distance_to(row.actor.global_position) < 36.0


## 转动相机时只留下不相互遮挡的名牌。当前交谈和已选指引优先。
func _layout_names() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or not _labels_enabled:
		return
	var rows := []
	for group: Dictionary in [people, vendors]:
		for i: int in group:
			var row: Dictionary = group[i]
			var recruit := row.has("ticket")
			var focused := _nearest == i if recruit else _service == i
			var key := "r%d/%d" % [i,row.ticket.gen] if recruit else "s%d" % i
			var distance := _hero.global_position.distance_to(row.actor.global_position)
			var label: Label3D = row.label
			label.visible = false
			if distance > (36.0 if recruit else 28.0) or camera.is_position_behind(label.global_position):
				continue
			var rank := -2.0 if focused else (-1.0 if tracking == key else distance)
			var at := camera.unproject_position(label.global_position)
			var w := float(label.text.get_slice("\n",0).length() + 1) * (18.0 if recruit else 17.0)
			var size := Vector2(w,52 if focused else 25) * (get_viewport().get_visible_rect().size.y / 810.0)
			rows.append([rank,label,Rect2(at - size * 0.5,size)])
	rows.sort_custom(func(a,b):return a[0] < b[0])
	var reserved: Array[Rect2] = []
	for entry: Array in rows:
		var rect: Rect2 = entry[2]
		var show_name := true
		for box: Rect2 in reserved:
			if box.intersects(rect):
				show_name = false
				break
		if show_name:
			entry[1].visible = true
			reserved.append(rect)


func _despawn(slot: int) -> void:
	people[slot].actor.visible = false
	people[slot].actor.queue_free()
	people.erase(slot)
	if slot == _nearest:
		_nearest = -1


func _caption(ticket: Dictionary) -> String:
	return "%s · %s" % [ticket.name, TIERS[ticket.tier]]


func _can_talk(actor: Actor) -> bool:
	var pos := _hero.global_position
	if pos.distance_squared_to(actor.global_position) > REACH * REACH or _hero.get("riding") or _hero.is_defeated():
		return false
	var ray := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 1.35,
			actor.global_position + Vector3.UP * 1.35, 1, [_hero.get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func candidate() -> Dictionary:
	var nearest := -1
	var distance := INF
	for slot: int in people:
		var person: Dictionary = people[slot]
		var actor: Actor = person.actor
		var sq := _hero.global_position.distance_squared_to(actor.global_position)
		if sq < distance and _can_talk(actor):
			nearest = slot
			distance = sq
	if _nearest != nearest:
		if people.has(_nearest):
			people[_nearest].label.text = _caption(people[_nearest].ticket)
		_nearest = nearest
		if people.has(_nearest):
			var current: Dictionary = people[_nearest]
			current.label.text = _caption(current.ticket) + "\nF　交谈"
	if _nearest < 0:
		return {}
	var focus: Dictionary = people[_nearest]
	focus.actor.face_toward(_hero.global_position - focus.actor.global_position)
	return focus.ticket


func confirm(ticket: Dictionary) -> bool:
	if ticket.is_empty() or ticket != candidate():
		return false
	var offer := _rules.quote(ticket)
	if offer.is_empty() or not _rules.hire(ticket):
		return false
	var row: Dictionary = people[ticket.slot]
	row["unit"] = offer.unit
	people.erase(ticket.slot)
	_nearest = -1
	row.label.visible = false
	row.actor.set_running(true)
	row["next"] = 1
	runners.append(row)
	sync()
	return true


## 已签入名册，走到城外后才可列阵。军情、随军和接战共用这个计数。
func departing() -> Dictionary:
	var counts := {}
	for row: Dictionary in runners:
		var id: String = row.unit
		counts[id] = int(counts.get(id,0))+1
	return counts


func tick(delta: float, allow: bool) -> void:
	if place.is_empty():
		return
	_elapsed += delta
	if _elapsed >= 0.45 or _last_pos.distance_squared_to(_hero.global_position) > 16.0:
		sync()
	if allow and (not candidate().is_empty() or service() != ""):
		var prompt: Label = _hero.get("mount_prompt")
		if prompt != null:
			prompt.visible = false
	_label_due -= delta
	if _labels_enabled and _label_due <= 0.0:
		_label_due = 0.09
		_layout_names()
	if not runners.is_empty():
		move_runners(delta)


## 逐段消费本帧路程，低帧率下仍按顺序经过街口、城门和瓮城。
func move_runners(delta: float) -> void:
	for i in range(runners.size() - 1, -1, -1):
		var runner: Dictionary = runners[i]
		var actor: Actor = runner.actor
		var path: PackedVector3Array = runner.route
		var pos := actor.global_position
		var left := SPEED * delta
		while left > 0.0 and runner.next < path.size():
			var offset := path[runner.next] - pos
			offset.y = 0.0
			actor.face_toward(offset)
			var length := offset.length()
			if length <= left:
				pos += offset
				left -= length
				runner.next += 1
			else:
				pos += offset * (left / length)
				left = 0.0
		pos.y = _ground.call(pos.x, pos.z)
		actor.global_position = pos
		if runner.next == path.size():
			actor.queue_free()
			runners.remove_at(i)
		else:
			actor.visible = pos.distance_squared_to(_hero.global_position) < 180.0 * 180.0
			actor.process_mode = Node.PROCESS_MODE_INHERIT if actor.visible else Node.PROCESS_MODE_DISABLED
