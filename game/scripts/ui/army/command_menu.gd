extends Control
## 依据《机制详解》指挥系统。指挥中保持鼠标捕获，镜头和世界照常运行。
const ROOT := ["移动指令","阵型指令","动作指令","停射 / 开射","下马 / 上马","委派指挥","快捷指令 4","快捷指令 5"]
const MOVE := ["前往此处","跟随","冲锋","向敌推进","向敌后退","立定","撤退"]
const SHAPE := ["线阵","盾墙","散阵","圆阵","方阵","楔阵","纵队","乱阵"]
const ACTION := ["面向指定方向","面向敌人","使用钝器","停射 / 开射","下马 / 上马","委派指挥"]
const LISTS := [ROOT,MOVE,SHAPE,ACTION]
const GOLD := Color("f2c87c")
const INK := Color("fff4de")
const PANEL := Color("161c1df2")
const RULE := Color("92734e")
var selected := 0
var page := 0
var counts := {}
var aim := Vector3.INF
var _world: Node
var _army
var _revision := -1


func setup(world:Node) -> void:
	_world = world
	_army = world.armies
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hide()


func _allowed() -> bool:
	return is_visible_in_tree() and not _world.tab_held and not _world.recruit_street.inside() \
			and not _world._soul and not _world._traveling and _world.boot_layer == null \
			and not _world.player.world_ui_blocked and not _world.player.is_defeated()


func choose(number:int) -> void:
	counts = _world.wilds.line.divisions() if _world.campaign.active_battle else _army.division_counts()
	if counts.is_empty():
		hide()
		_world.toast("没有可指挥的士兵")
		return
	if _world.recruit_street.inside():
		hide()
		_world.toast("部队在城外候命")
		return
	selected = number if counts.has(number) else 0
	_revision = _army.revision
	page = 0
	show()
	queue_redraw()


func handle(code:Key) -> bool:
	if code>=KEY_0 and code<=KEY_9:
		choose(code-KEY_0)
		return true
	if not visible:
		return false
	if code==KEY_ESCAPE:
		if page==0:
			hide()
		else:
			page = 0
			queue_redraw()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return true
	if code<KEY_F1 or code>KEY_F8:
		if code in [KEY_I,KEY_P,KEY_C,KEY_F,KEY_M,KEY_B,KEY_V,KEY_J,KEY_T,KEY_TAB,KEY_BACKSPACE]:
			hide()
		return false
	var index := int(code-KEY_F1)
	if page==0 and index<3:
		page = index+1
		aim = _target()
		queue_redraw()
	elif index < LISTS[page].size():
		_issue(index)
	return true


func _target() -> Vector3:
	var cam: Camera3D = _world.player.camera_3d
	var pos := cam.global_position
	var ray := -cam.global_basis.z
	# 从镜头沿地表采样。只认已加载的地面，避开自己、马车和其他角色。
	var terrain = _world._stream_tiles
	if terrain == null:
		return Vector3.INF
	var prev := pos
	for i in range(1,181):
		var p := pos+ray*float(i)
		var h:float = terrain.surface_y(p.x,p.z)
		if is_finite(h) and p.y<=h:
			var low := prev
			var high := p
			for j in 6:
				var mid := low.lerp(high,0.5)
				if mid.y>terrain.surface_y(mid.x,mid.z):
					low = mid
				else:
					high = mid
			return high
		prev = p
	return Vector3.INF


func _process(_dt:float) -> void:
	if not visible:
		return
	if not _allowed():
		hide()
		return
	if _army.revision!=_revision:
		choose(selected)
	if page==1 or page==3:
		aim = _target()
		queue_redraw()


func _enemy(pos:Vector2) -> Vector2:
	var best := Vector2.INF
	var distance := 180.0
	for e in get_tree().get_nodes_in_group("enemy"):
		if not e is Node3D or (e.has_method("is_dead") and e.is_dead()):
			continue
		var p := Vector2(e.global_position.x,e.global_position.z)
		if p.distance_to(pos)<distance:
			distance = p.distance_to(pos)
			best = p
	return best


func _issue(i:int) -> void:
	var groups := counts.keys() if selected==0 else [selected]
	var combat: bool = _world.campaign.active_battle
	var ranks = _world.wilds.line if combat else _world.field_column.ranks
	var title:String = LISTS[page][i]
	var heading:Vector2 = _world.field_column._view()
	var here := Vector2(_world.player.global_position.x,_world.player.global_position.z)
	var message := ""
	if page==2:
		ranks.issue(groups,"shape",i,heading)
	elif page==1:
		match i:
			0:
				aim = _target()
				if not aim.is_finite():
					_world.toast("将视线对准 180 米内的地面，再按 F1")
					return
				ranks.issue(groups,"move",Vector2(aim.x,aim.z),heading)
			1: ranks.issue(groups,"follow",true,heading)
			5: ranks.issue(groups,"hold",true,heading)
			2,3,4,6:
				var enemy := _enemy(here)
				if not enemy.is_finite() and i!=6:
					_world.toast("附近没有可见敌军")
					return
				var toward := here.direction_to(enemy) if enemy.is_finite() else heading
				var target := enemy
				if i==3: target = here.move_toward(enemy,20.0)
				if i==4: target = here-toward*12.0
				if i==6: target = here-toward*55.0
				var mode: String = {2:"charge",3:"advance",4:"back",6:"retreat"}[i] if combat else "move"
				ranks.issue(groups,mode,target,toward)
	elif page==3 and i<=1:
		if i==1:
			var enemy := _enemy(here)
			if not enemy.is_finite():
				_world.toast("附近没有可见敌军")
				return
			heading = here.direction_to(enemy)
		ranks.issue(groups,"face",true,heading)
	elif i>=6:
		_world.toast("该快捷指令尚未设置")
		return
	else:
		# 记录交战偏好，行军模型不模拟射击、上下马或自动交战。
		var key:String = ["","","blunt","hold_fire","dismount","delegate"][i]
		var value := not bool(ranks.orders.get(groups[0],{}).get(key,false))
		ranks.issue(groups,key,value,heading)
		message = "" if combat else "　已记录，行军中不执行战斗动作"
		title = [["",""],["",""],["正常装备","使用钝器"],["开射","停射"],["上马","下马"],["收回指挥","委派指挥"]][i][int(value)]
	_world.toast("%s　·　%s%s" % [_army.division_name(selected),title,message])
	hide()


func _draw() -> void:
	var font := get_theme_default_font()
	var k := clampf(minf(size.x/1300.0,size.y/725.0),0.62,1.4)
	draw_set_transform(Vector2.ZERO,0,Vector2.ONE*k)
	var screen := size/k
	var y := 109.0
	for g in counts:
		var active:bool = selected==0 or selected==g
		draw_rect(Rect2(25,y,247,44),Color("773d2bf5") if active else PANEL)
		draw_rect(Rect2(25,y,247,44),GOLD if active else RULE,false)
		draw_string(font,Vector2(38,y+29),str(g),HORIZONTAL_ALIGNMENT_LEFT,-1,18,GOLD)
		draw_string(font,Vector2(66,y+29),_army.division_name(g),HORIZONTAL_ALIGNMENT_LEFT,145,17,INK)
		draw_string(font,Vector2(202,y+29),str(counts[g]),HORIZONTAL_ALIGNMENT_RIGHT,55,17,GOLD)
		y += 49
	var entries:Array = LISTS[page]
	var x := (screen.x-entries.size()*138.0)*0.5
	y = screen.y-161
	for i in entries.size():
		var rect := Rect2(x+3,y,132,65)
		draw_rect(rect,PANEL)
		draw_rect(rect,RULE,false)
		draw_string(font,Vector2(x+3,y+23),"F%d" % (i+1),HORIZONTAL_ALIGNMENT_CENTER,132,16,GOLD)
		draw_string(font,Vector2(x+3,y+49),entries[i],HORIZONTAL_ALIGNMENT_CENTER,132,16,Color("b8ab93") if page==0 and i>=6 else INK)
		x += 138
	var hint := "0  全军　　 Esc  取消" if page==0 else "Esc  返回"
	if page==1:
		var mid := screen*0.5
		draw_arc(mid,10,0,TAU,32,GOLD,2,true)
		draw_circle(mid,2.5,INK)
		hint = "移动鼠标瞄准地面　　F1  确认位置　　Esc  返回"
		if aim.is_finite():
			hint = "%d 米　　 " % roundi(aim.distance_to(_world.player.global_position))+hint
		else:
			hint = "视线超出范围　　"+hint
	draw_rect(Rect2(screen.x*0.5-262,y-44,524,37),PANEL)
	draw_string(font,Vector2(0,y-19),hint,HORIZONTAL_ALIGNMENT_CENTER,screen.x,16,INK)
