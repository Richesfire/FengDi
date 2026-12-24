extends Control
## 短按仍然上马。只有按下时瞄准的同一匹马仍可接近，才允许长按进入换甲。
const Keys := preload("res://scripts/input/bindings.gd")
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Art := preload("res://scripts/ui/common/equipment_art.gd")
const Categories := preload("res://scripts/items/item_categories.gd")
const Gear := preload("res://scripts/world/world_gear.gd")
const Horse := preload("res://action/scripts/horse.gd")
const HOLD := .3
const MID := HORIZONTAL_ALIGNMENT_CENTER
var entries: Array[String] = []
var selected := -1
var _world: Node
var _hero: CharacterBody3D
var _horse: Horse
var _time := 0.0
var _cursor := Vector2.ZERO
var _hidden: Array[CanvasLayer] = []
var _version := []
var _controls := false


func setup(world: Node) -> void:
	_world = world
	_hero = world.player
	_hero.allow_horse_wheel = true
	name = "HorseWheel"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hide()


func arm() -> void:
	_horse = null
	_time = 0.0
	if _hero.riding or _world.campaign.active_battle or not _world._can_wheel() or _hero.lmb_held:
		return
	_horse = _hero._find_mount_target().get("horse")


func _valid() -> bool:
	return is_instance_valid(_horse) and not _hero.riding and not _world.campaign.active_battle and _hero.kit_ready() \
			and _world._can_wheel() and not _hero.is_holding_cam and not _hero.lmb_held and not _hero.is_hit_stunned() \
			and _world.campaign.stables.available(_horse.horse_id) and _horse==_hero._find_mount_target().get("horse")


func _process(delta: float) -> void:
	if not is_instance_valid(_hero):
		return
	_hero.horse_wheel_pending = false
	if visible or _horse==null:
		return
	if not _world._short_interact:
		_horse = null
		return
	if not _valid() or not _hero.town_prompt.is_empty():
		_horse = null
		_world._short_interact = false
		return
	_time += minf(delta,.1)
	_hero.horse_wheel_pending = _time>=.12 and _time<HOLD
	if _time>=HOLD:
		_open()


func _open() -> void:
	var game = _world.campaign
	var gear: Gear = game.gear
	_version = [gear.revision,game.stables.revision]
	entries.clear()
	entries.append(game.stables.barding(_horse.horse_id,gear))
	for id: String in Categories.sorted_ids(gear,gear.bag.stock.keys()):
		if gear.slot(id)==Gear.Equip.MOUNT_SLOT and gear.bag.count(id)>0:
			entries.append(id)
	_cursor = Vector2.ZERO
	selected = -1
	_world._short_interact = false
	_controls = _hero.is_processing_input()
	_hero.release_world_controls()
	_hero.set_process_input(false)
	_hero.world_ui_blocked = true
	for layer in [_world.ui_layer,_hero.get_node_or_null("PlayerHUD"),_world.get_node_or_null("UI")]:
		if layer is CanvasLayer and layer.visible:
			_hidden.append(layer)
			layer.hide()
	_world.recruit_street.show_labels(false)
	get_tree().paused = true
	show()
	queue_redraw()
	Ink.show_in(self,Vector2.ZERO,.13)


func _finish(commit: bool) -> void:
	if not visible:
		return
	var game = _world.campaign
	var notice := ""
	if commit and selected>=0:
		if not _valid() or _version!=[game.gear.revision,game.stables.revision]:
			notice = "坐骑或行囊已改变，本次未更换"
		elif selected!=0 or entries[0]!="":
			var item := entries[selected] if selected>0 else ""
			notice = game.stables.fit(_horse.horse_id,item,game.gear,game.personal_capacity()*game.March.OVERLOAD_HARD)
			if notice=="":
				game.revision += 1
				_world.remounts.sync_armor()
				_world._save_game()
				notice = "马甲已收回行囊" if item=="" else "已为这匹马穿上"+game.gear.display_name(item)
	_horse = null
	_world._short_interact = false
	hide()
	for layer in _hidden:
		if is_instance_valid(layer):
			layer.show()
	_hidden.clear()
	_world.recruit_street.show_labels(true)
	_hero.world_ui_blocked = false
	if _controls and not _hero.is_defeated():
		_hero.set_process_input(true)
	get_tree().paused = false
	if not notice.is_empty():
		_world.toast(notice)


func _input(e: InputEvent) -> void:
	if not visible:
		return
	get_viewport().set_input_as_handled()
	if e is InputEventKey:
		if e.echo:
			return
		if Keys.code(e)==KEY_F and not e.pressed:
			_finish(true)
		elif e.pressed and Keys.code(e) in [KEY_ESCAPE,KEY_TAB]:
			_finish(false)
		return
	if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_RIGHT and e.pressed:
		_finish(false)
		return
	if e is InputEventMouseMotion:
		_cursor = (_cursor+e.relative/maxf(.1,_scale())).limit_length(182.)
		if _cursor.length()<30.:
			selected = -1
		elif entries.size()==1:
			selected = 0 if _cursor.normalized().dot(Vector2.UP)>.69 else -1
		else:
			selected = posmod(roundi(Vector2.UP.angle_to(_cursor)*entries.size()/TAU),entries.size())
		queue_redraw()


func _notification(what: int) -> void:
	if what==NOTIFICATION_APPLICATION_FOCUS_OUT and visible and is_inside_tree() and _world!=null:
		_finish(false)


func _scale() -> float:
	return minf(size.x/1100.,size.y/740.)


func _text(value: String, at: Vector2, px: float, color: Color, width := 380., font := "body") -> void:
	Ink.text(self,value,at-Vector2(width*.5,0),px,color,font,MID,width)


func _draw() -> void:
	if not visible or entries.is_empty():
		return
	draw_rect(Rect2(Vector2.ZERO,size),Color("070d12ad"))
	draw_set_transform(size*.5,0.,Vector2.ONE*_scale())
	var gear: Gear = _world.campaign.gear
	draw_circle(Vector2.ZERO,264.,Color("0c1314b8"))
	for r: float in [103.,113.,252.,261.]:
		draw_arc(Vector2.ZERO,r,0.,TAU,112,Color("ae936588"),1.3,true)
	var span := TAU/entries.size()
	for i in entries.size():
		var angle := span*i-PI*.5
		var dir := Vector2.from_angle(angle)
		var stop := minf(span*.49,1.2)
		var item := entries[i]
		var lit := i==selected
		var color := Ink.GOLD if i==0 or lit else Ink.PAPER
		if lit:
			draw_arc(Vector2.ZERO,181.,angle-stop,angle+stop,52,Color("b67d3644"),132.,true)
		draw_arc(Vector2.ZERO,250.,angle-stop,angle+stop,52,Ink.GOLD if lit else Color("92765474"),3.3 if lit else 1.5,true)
		var at := dir*182.
		Ink.diamond(self,dir*257.,5.5 if lit else 3.,color)
		if item!="":
			var pic := Art.texture(item)
			if pic:
				draw_texture_rect(pic,Rect2(at-Vector2(36,52),Vector2(72,67)),false)
		else:
			Ink.diamond(self,at-Vector2(0,17),18.,Color("b29e76"),true)
		_text(gear.display_name(item) if item!="" else "未着甲",at+Vector2(0,29),17.,color,158.)
		_text("当前穿戴" if i==0 else "行囊 × %d"%gear.bag.count(item),at+Vector2(0,51),13.,Ink.GOLD if i==0 else Ink.MUTED,152.)
	draw_circle(Vector2.ZERO,100.,Color("151d1ff2"))
	_text("马　甲",Vector2(0,-24),27.,Ink.GOLD,179.,"serif")
	var note := "移向一副马甲" if entries.size()>1 else "行囊暂无马甲"
	if selected==0:
		note = "卸回行囊" if entries[0]!="" else "未着甲"
	elif selected>0:
		note = "更换" if entries[0]!="" else "穿上"
	_text(note,Vector2(0,19),16.,Ink.PAPER,182.)
	Ink.diamond(self,_cursor,5.5,Ink.PAPER)
	_text("松开 "+Keys.caption("interact")+" 确认　·　移回中心或按右键取消",Vector2(0,307),18.,Ink.PAPER,736.)
