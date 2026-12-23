extends RefCounted
## 只呈现本城未派出的驻军，不生成野外队伍、不改兵籍。换防时按同一个城池时钟恢复巡逻位置。
const Ramparts := preload("res://scripts/settlements/ramparts.gd")
const Actor := preload("res://scripts/settlements/recruit_actor.gd")
const Outfit := preload("res://scripts/world/world_outfit.gd")
const Rack := preload("res://action/scripts/carry_rig.gd")
const Keys := preload("res://scripts/input/bindings.gd")
const WATCH := [Vector3.BACK,Vector3.FORWARD,Vector3.RIGHT,Vector3.LEFT]
const SIGHT := 122.
const SPEED := 1.42
var game
var actors := {}
var nation := ""
var post := ""
var available := 0
var _scan := 0.
var _clock := 0.


func clear() -> void:
	for row: Dictionary in actors.values():
		_remove(row)
	actors.clear()
	nation = ""
	post = ""
	available = 0
	_scan = 0.


func _remove(row: Dictionary) -> void:
	if is_instance_valid(row.actor):
		row.actor.hide()
		row.actor.queue_free()


func _shift(city: Dictionary, slot: int, k: int) -> Dictionary:
	var direction: Vector3 = WATCH[slot%4]
	var side := -1. if (slot/4)%2==0 else 1.
	var along := Vector3(direction.z,0,-direction.x)*side
	var gate := maxf(19.5,15.*float(city.wall_scale))
	var axis := float(city.half)
	var spacing := 84.
	var begin := gate+spacing*k
	var end := minf(begin+(31. if k==0 else 55.),axis-19.)
	var lift := .025
	var ledge := Ramparts.WALK_INSET*minf(1.,float(city.wall_scale))
	var center := Vector3(city.center.x,float(city.wall_top)+lift,city.center.z)+direction*(axis-ledge)
	return {"origin":center+along*begin,"along":along,"span":end-begin,"out":direction,
			"phase":posmod(hash([city.id,slot]),103)*.37,"rate":SPEED+.06*(slot%3)-.06}


func _make(street, row: Dictionary, slot: int) -> void:
	var actor := Actor.new()
	street.add_child(actor)
	actor.name = "Guard_%d"%slot
	var grade := 4 if slot%5==0 else 3
	actor.setup(grade,hash([post,slot,nation]))
	Outfit.apply(actor.get_child(0),Outfit.uniform(grade),false)
	var rig := Rack.new()
	rig.setup(actor.get_child(0).get_node("ren/Skeleton3D"))
	var weapon := "w_spear_t1" if slot%2==0 else "w_sword_t1"
	rig.present([weapon],"","","waist")
	var label := Label3D.new()
	actor.add_child(label)
	label.position.y = 2.25
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.fixed_size = true
	label.font_size = 28
	label.pixel_size = .00105
	label.outline_size = 7
	label.modulate = Color("dec699")
	label.text = nation+"  ·  城卫"
	label.hide()
	row["actor"] = actor
	row["rig"] = rig
	row["label"] = label
	actors[slot] = row


func _nearby(street, city: Dictionary, eye: Vector3) -> void:
	var id: String = city.id
	var garn: Dictionary = game.war.garrisons.get(id,{})
	var next: String = garn.get("owner","")
	if next!=nation or id!=post:
		clear()
	post = id
	nation = next
	available = game.parties._available_guards(id) if next!="" else 0
	var axis := float(city.half)
	var used := {}
	var max_index := maxi(1,ceili((axis-40.)/84.))
	for i in mini(available,8*max_index):
		var row: Dictionary = actors.get(i,{})
		if row.is_empty():
			row = _shift(city,i,i/8)
		if row.span<6.:
			continue
		var mid: Vector3 = row.origin+row.along*float(row.span)*.5
		if mid.distance_squared_to(eye)>SIGHT*SIGHT:
			continue
		used[i] = true
		if not actors.has(i):
			_make(street,row,i)
	for old in actors.keys():
		if not used.has(old):
			_remove(actors[old])
			actors.erase(old)


func tick(street, delta: float) -> void:
	if game==null:
		return
	var place: Dictionary = street.place
	var eye: Vector3 = street._hero.global_position
	if not place.has("wall_top") or absf(maxf(absf(eye.x-place.center.x),absf(eye.z-place.center.z))-float(place.half))>SIGHT:
		if post!="":
			clear()
		return
	_scan -= delta
	if _scan<=0. or place.id!=post:
		_nearby(street,place,eye)
		_scan = .35
	_clock = game._clock.minute*3.
	for row: Dictionary in actors.values():
		var actor: Actor = row.actor
		var length: float = row.span
		var t := fposmod(_clock*float(row.rate)+float(row.phase),2.*length+6.)
		var forward := t<length+3.
		if not forward:
			t -= length+3.
		var walking := t<length
		var offset := minf(t,length) if forward else maxf(0.,length-t)
		actor.global_position = row.origin+row.along*offset
		actor.face_toward((row.along if forward else -row.along) if walking else row.out)
		actor.stride(row.rate if walking else 0.)
		var names: bool = street._labels_enabled and Keys.held("names") and eye.distance_squared_to(actor.global_position)<46.*46.
		row.label.visible = names and street._clear_path(street._hero.camera_3d.global_position,actor.global_position+Vector3.UP*1.61)
