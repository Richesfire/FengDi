extends Node3D

const Keys := preload("res://scripts/input/bindings.gd")
## 城镇中的三维候选、近身交互与出城跑动。兵源和金钱由 recruitment 管理。
const Terrain := preload("res://scripts/terrain/terrain.gd")
const Rules := preload("res://scripts/settlements/recruitment.gd")
const Actor := preload("res://scripts/settlements/recruit_actor.gd")
const Town := preload("res://scripts/settlements/recruit_town.gd")
const Cities := preload("res://scripts/settlements/city.gd")
const Outfit := preload("res://scripts/world/world_outfit.gd")
const Speech := preload("res://scripts/ui/town/town_dialogue.gd")
const Watch := preload("res://scripts/settlements/wall_watch.gd")
var watch := Watch.new()
const Names := preload("res://scripts/settlements/town_people.gd")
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
var _show_names := false
var _faded := {}
var _fade := 0.0


func setup(rules: Rules, hero: CharacterBody3D, ground: Callable) -> void:
	_rules = rules
	_hero = hero
	_ground = ground


func clear() -> void:
	watch.clear()
	_clear_view({},1.0)
	for child in get_children():
		child.visible = false
		child.queue_free()
	if is_instance_valid(_hero):
		_hero.town_prompt = ""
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
	Names.arrange(place)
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
	if not place.get("shops",[]).is_empty() and not place.shops[0].has("ref"):
		Names.arrange(place)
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
			var clothes := Outfit.uniform(ticket.tier) if ticket.tier>1 and place.faction=="秦" else {"身":"qin_body_t1","腿":"qin_boot_t1"}
			Speech.dress(actor,{"seed":posmod(hash([place.id,slot,ticket.gen]),2_000_000_000),"outfit":clothes})
			actor.global_position = pos
			var count: int = place.get("gather_size",0)
			var toward := route[1]-pos
			if count>0:
				toward = Vector3.ZERO
				var start := int(ticket.route)-(int(ticket.route)%count)
				for j in count:
					toward += place.routes[start+j][0]-pos
			actor.face_toward(toward)
			var label := Label3D.new()
			actor.add_child(label)
			label.position.y = 2.09
			label.no_depth_test = true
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
		current.label.visible = false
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
			var actor: Node3D = Node3D.new() if shop.door else Actor.new()
			add_child(actor)
			actor.global_position = shop.at
			if not shop.door:
				actor.setup(1,shop.seed)
				Speech.dress(actor,shop)
				actor.face_toward(shop.facing)
			var signboard := Label3D.new()
			actor.add_child(signboard)
			signboard.position.y = 2.09
			signboard.no_depth_test = true
			signboard.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			signboard.fixed_size = true
			signboard.font_size = 32
			signboard.pixel_size = 0.00104
			signboard.outline_size = 9
			signboard.modulate = Color("a7cabc")
			signboard.text = Names.caption(shop) if not shop.door else ""
			vendors[i] = {"actor": actor, "label": signboard, "shop": shop}
		var row: Dictionary = vendors[i]
		row.actor.global_position.y = _ground.call(shop.at.x, shop.at.z)
		row.label.visible = false


## 鼠标视线优先。距离只打破视线相近的平局，隔墙、身后或骑行中都不能交谈。
func _clear_path(from: Vector3, to: Vector3) -> bool:
	var exclude: Array[RID] = [_hero.get_rid()]
	if _hero.riding and is_instance_valid(_hero.mount_horse):
		exclude.append(_hero.mount_horse.get_rid())
	var ray := PhysicsRayQueryParameters3D.create(from,to,1,exclude)
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func _can_talk(row: Dictionary) -> bool:
	var pos := _hero.global_position
	var there: Vector3 = row.actor.global_position
	var reach := REACH
	if _hero.riding:
		if not row.has("shop") or row.shop.role!="stable" or not is_instance_valid(_hero.mount_horse) \
				or absf(_hero.mount_horse.speed)>0.45 or _hero.is_mounting or _hero.is_dismounting:
			return false
		reach = 4.5
		pos = _hero.mount_horse.global_position
	if _hero.is_defeated() or absf(pos.y-there.y)>2.25 or Vector2(pos.x,pos.z).distance_squared_to(Vector2(there.x,there.z))>reach*reach:
		return false
	var eye := pos+Vector3.UP*(2.12 if _hero.riding else 1.54)
	# 视线落在摊主面部，低矮的拴马栏、案几不会被当作整面墙。
	var head: Vector3 = there+Vector3.UP*(1.58*row.actor.scale.y)
	if _clear_path(eye,head):
		return true
	var shoulder := Vector3.UP.cross(head-eye).normalized()*.16
	return _clear_path(eye,head+shoulder-Vector3.UP*.17) or _clear_path(eye,head-shoulder-Vector3.UP*.17)


func _score(camera: Camera3D, at: Vector3) -> float:
	var delta := at-_hero.global_position
	var distance := Vector2(delta.x,delta.z).length()
	if camera==null:
		return distance
	var pt := at+Vector3.UP*1.25
	var facing := -camera.global_basis.z
	var align := Vector2(facing.x,facing.z).normalized().dot(Vector2(delta.x,delta.z).normalized())
	if camera.is_position_behind(pt) or (distance>1.3 and align<0.06):
		return INF
	var view := get_viewport().get_visible_rect().size
	var center := camera.unproject_position(pt)-view*0.5
	if absf(center.x)>view.x*.43 or absf(center.y)>view.y*.46:
		return INF
	return Vector2(center.x,center.y*0.62).length()/maxf(view.y,1.0)+distance*.009


func focus() -> Dictionary:
	_nearest = -1
	_service = -1
	if not inside() or _hero.is_mounting or _hero.is_dismounting:
		return {}
	var camera := get_viewport().get_camera_3d()
	var best := INF
	var focus_row := {}
	for group: Dictionary in [people,vendors]:
		for i: int in group:
			var row: Dictionary = group[i]
			if not _can_talk(row):
				continue
			var score := _score(camera,row.actor.global_position)
			if score<best:
				best = score
				focus_row = row
				_nearest = i if row.has("ticket") else -1
				_service = i if row.has("shop") else -1
	if not focus_row.is_empty() and not _hero.riding:
		var mount: Dictionary = _hero._find_mount_target()
		if not mount.is_empty() and _score(camera,mount.horse.global_position)+.028<best:
			_nearest = -1
			_service = -1
			return {}
	if not focus_row.is_empty() and focus_row.actor is Actor:
		focus_row.actor.face_toward(_hero.global_position-focus_row.actor.global_position)
	return focus_row


func target_key(row: Dictionary) -> String:
	if row.has("ticket"):
		return "%s/r%d/%d"%[place.id,row.ticket.slot,row.ticket.gen]
	return row.shop.ref if row.has("shop") else ""


func service() -> String:
	var row := focus()
	return row.shop.page if row.has("shop") else ""


func candidate() -> Dictionary:
	return focus().get("ticket",{})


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
		item["role"] = shop.role
		item.detail = {"forge":"个人试装与军队打造", "tavern":"结识同伴", "market":"集市买卖", "post":"承接递送", "inn":"投宿休养", "official":"拜会当地长官"}.get(shop.page, "")
		records.append(item)
	records.sort_custom(func(a, b): return a.distance < b.distance)
	return records


func _directions(key: String, title: String, ward: String, at: Vector3) -> Dictionary:
	var d := at - _hero.global_position
	var dist := Vector2(d.x, d.z).length()
	var dir: String = DIRECTIONS[posmod(roundi(atan2(d.z, d.x) * 4.0 / PI), 8)]
	return {"key":key, "title":title, "ward":ward, "distance":dist, "at":at,
			"bearing": "%s %d 米" % [dir, roundi(dist)] if dist > REACH else "已到附近 · %s 互动" % Keys.caption("interact")}


func recruit_hint() -> String:
	if _tickets.is_empty():
		return "民坊暂时无人应募"
	if tracking != "":
		return guide
	var where := guide if guide != "" else "募兵　就在附近"
	return where + ("，下马后按 %s 交谈" if _hero.get("riding") else "，走近按 %s 交谈") % Keys.caption("interact")


func show_labels(enabled: bool) -> void:
	_labels_enabled = enabled
	if not enabled:
		_clear_view({},1.0)
	_label_due = 0.0
	_show_names = false
	_hero.town_prompt = ""
	for row: Dictionary in vendors.values()+people.values():
		row.label.visible = false


## 转动相机时只留下不相互遮挡的名牌。当前交谈和已选指引优先。
func _layout_names() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or not _show_names:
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
			if label.text=="" or distance > (36.0 if recruit else 28.0) or camera.is_position_behind(label.global_position) or not _clear_path(camera.global_position,row.actor.global_position+Vector3.UP*1.55):
				continue
			var rank := -2.0 if focused else (-1.0 if tracking == key else distance)
			var at := camera.unproject_position(label.global_position)
			var w := float(label.text.get_slice("\n",0).length() + 1) * (18.0 if recruit else 17.0)
			var size := Vector2(w,25) * (get_viewport().get_visible_rect().size.y / 810.0)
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


## 始终由镜头选中的人开口。只有同一个坊口的这一小团人能列入本次交谈。
func group_offer(ticket: Dictionary) -> Array:
	var batch := []
	if ticket.is_empty() or not people.has(ticket.slot) or people[ticket.slot].ticket!=ticket \
			or not _can_talk(people[ticket.slot]):
		return batch
	var count: int = place.get("gather_size",1)
	var first := int(ticket.slot) - int(ticket.slot)%count
	for step in count:
		var slot := first+posmod(int(ticket.slot)-first+step,count)
		if not people.has(slot):
			continue
		var member: Dictionary = people[slot].ticket
		if member.ward!=ticket.ward or int(member.route)/count!=int(ticket.route)/count:
			continue
		var offer := _rules.quote(member)
		if offer.is_empty():
			if step==0:
				return []
			continue
		offer["ticket"] = member
		batch.append(offer)
	return batch


func confirm_group(speaker: Dictionary, chosen: Array) -> bool:
	var batch := group_offer(speaker)
	if batch.is_empty() or chosen.is_empty():
		return false
	var units := {}
	for offer: Dictionary in batch:
		units[offer.ticket.slot] = offer.unit
	for ticket in chosen:
		if not ticket is Dictionary or not units.has(ticket.get("slot")) or people[ticket.slot].ticket!=ticket:
			return false
	if not _rules.hire_group(chosen):
		return false
	for i in chosen.size():
		var ticket: Dictionary = chosen[i]
		var row: Dictionary = people[ticket.slot]
		row["unit"] = units[ticket.slot]
		people.erase(ticket.slot)
		row.label.visible = false
		row.actor.set_running(true)
		row["next"] = 1
		# 汇入大道时略微错开，避免几个人同时压在一个门洞点上。
		row["delay"] = .17*i
		runners.append(row)
	_nearest = -1
	sync()
	return true


## 已签入名册，走到城外后才可列阵。军情、随军和接战共用这个计数。
func departing() -> Dictionary:
	var counts := {}
	for row: Dictionary in runners:
		var id: String = row.unit
		counts[id] = int(counts.get(id,0))+1
	return counts


## 仅在贴近且本人挡住交谈对象时淡出外观，不移动游戏镜头，也不影响碰撞与瞄准。
func _clear_view(focus_row: Dictionary, delta: float) -> void:
	var target := 0.0
	if not focus_row.is_empty():
		var camera := get_viewport().get_camera_3d()
		if camera!=null:
			var head: Vector3 = focus_row.actor.global_position+Vector3.UP*1.48
			var screen := camera.unproject_position(head)
			var center := camera.unproject_position(_hero.global_position+Vector3.UP*1.26)
			var zone := get_viewport().get_visible_rect().size.y
			if absf(screen.x-center.x)<zone*.092 and absf(screen.y-center.y)<zone*.205:
				target = .48
	if _fade==0.0 and target==0.0:
		return
	if _faded.is_empty() and target>0:
		for n in _hero.find_children("*","GeometryInstance3D",true,false):
			if n.is_visible_in_tree():
				_faded[n] = n.transparency
	_fade = move_toward(_fade,target,delta*5.6)
	for mesh in _faded:
		if is_instance_valid(mesh):
			mesh.transparency = lerpf(_faded[mesh],1.0,_fade)
	if _fade==0:
		_faded.clear()


func tick(delta: float, allow: bool) -> void:
	watch.tick(self,delta)
	if place.is_empty():
		return
	_elapsed += delta
	if _elapsed >= 0.45 or _last_pos.distance_squared_to(_hero.global_position) > 16.0:
		sync()
	var picked := focus() if allow else {}
	_clear_view(picked,delta)
	_hero.town_prompt = ""
	if not picked.is_empty():
		var line: String = "进入 "+str(picked.shop.name) if picked.has("shop") and picked.shop.door else "交谈"
		_hero.town_prompt = Keys.caption("interact")+"  ·  "+line
	var names := _labels_enabled and inside() and Keys.held("names")
	if names!=_show_names:
		_show_names = names
		_label_due = 0.0
		if not names:
			for row: Dictionary in vendors.values()+people.values():
				row.label.visible = false
	_label_due -= delta
	if _show_names and _label_due <= 0.0:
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
		var wait := minf(delta,float(runner.get("delay",0.)))
		runner.delay = float(runner.get("delay",0.))-wait
		var left := SPEED * (delta-wait)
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
