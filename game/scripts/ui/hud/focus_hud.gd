extends Control
## 玩家眼前的对象、交互键和本人战果。在玩家实际使用的视口里绘制，校场也共用。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Trace := preload("res://action/scripts/blade_trace.gd")
const Keys := preload("res://scripts/input/bindings.gd")
const PAPER := Color("fff6df")
const SHADOW := Color("160f0ce6")
const LIFE := 3.0
const ROWS := 5
var actor: CharacterBody3D
var verb: Label
var subject := ""
var target_name := ""
var hits: Array[Dictionary] = []
var bottom_pad := 0.0:
	set(value):
		bottom_pad = value
		if is_node_ready() and verb:
			_layout()
var _target_alpha := 0.0
var _key := ""
var _key_rect := Rect2()
var _subject_y := 0.0
var _k := 1.0
var _alpha := 0.0
var _wanted := false
var _rim := ShaderMaterial.new()
var _marked: Node3D
var _outlined: Array[GeometryInstance3D] = []
var _ray := PhysicsRayQueryParameters3D.new()
var _target: CharacterBody3D


func setup(hero: CharacterBody3D, label: Label) -> void:
	name = "FocusHUD"
	actor = hero
	verb = label
	mouse_filter = MOUSE_FILTER_IGNORE
	label.get_parent().add_child(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	verb.mouse_filter = MOUSE_FILTER_IGNORE
	verb.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	verb.add_theme_font_override("font", Ink.font("script"))
	verb.add_theme_color_override("font_color", PAPER)
	verb.add_theme_color_override("font_outline_color", SHADOW)
	verb.hide()
	_rim.shader = preload("res://shaders/interact_rim.gdshader")
	_ray.collision_mask = Trace.BODY_MASK
	_ray.hit_from_inside = true
	resized.connect(_layout)
	_layout()


func _layout() -> void:
	_k = clampf(minf(size.x/1280.0, size.y/720.0), .64, 2.8)
	_subject_y = size.y - (37.0+bottom_pad)*_k
	var em := maxi(13,roundi(21*_k))
	verb.add_theme_font_size_override("font_size",em)
	verb.add_theme_constant_override("outline_size",maxi(3,roundi(4*_k)))
	var w := Ink.font("script").get_string_size(verb.text,HORIZONTAL_ALIGNMENT_LEFT,-1,em).x
	var key_w := maxf(20*_k,_width(_key,15,"body")+10*_k)
	var x := (size.x - key_w - 10*_k - w)*.5
	var y := _subject_y - 28*_k
	_key_rect = Rect2(Vector2(x,y-10*_k).round(),Vector2(key_w,20*_k).round())
	verb.size = Vector2(ceilf(w)+2,30*_k)
	verb.position = Vector2(x+key_w+10*_k-1,y-verb.size.y*.5).round()
	queue_redraw()


func prompt(action: String, title := "", prop: Node3D = null) -> void:
	_wanted = not action.is_empty()
	_mark(prop if _wanted else null)
	if not _wanted:
		verb.hide()
		_alpha = 0.0
		if not subject.is_empty():
			subject = ""
			queue_redraw()
		return
	var key := Keys.caption("interact")
	if verb.text!=action or subject!=title or _key!=key:
		verb.text = action
		subject = title
		_key = key
		_layout()
	verb.visible = true


func _mark(prop: Node3D) -> void:
	if prop == _marked and (prop != null or _outlined.is_empty()):
		return
	for mesh in _outlined:
		if is_instance_valid(mesh) and mesh.material_overlay == _rim:
			mesh.material_overlay = null
	_outlined.clear()
	_marked = prop
	if not is_instance_valid(prop):
		return
	var parts := prop.find_children("*","MeshInstance3D",true,false)
	if prop is MeshInstance3D:
		parts.append(prop)
	for part: MeshInstance3D in parts:
		if part.mesh and part.is_visible_in_tree() and part.material_overlay == null \
				and part.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			part.material_overlay = _rim
			_outlined.append(part)


func _exit_tree() -> void:
	_mark(null)


func clear() -> void:
	_target = null
	prompt("")
	if not hits.is_empty() or not target_name.is_empty():
		hits.clear()
		target_name = ""
		_target_alpha = 0.0
		queue_redraw()


func clearance() -> float:
	if not hits.is_empty():
		return (137+31*(hits.size()-1))*_k
	if _wanted or _target_alpha>0:
		return 108*_k
	return 0.0


func _in_control() -> bool:
	# 观察模式暂停玩家表现，摄像机仍然存在。此时不应把旁观视角当成玩家视线。
	return is_instance_valid(actor) and actor.is_processing() and not actor.world_ui_blocked \
			and not actor.is_defeated() and actor.is_visible_in_tree() and actor.camera_3d and actor.camera_3d.current


func _physics_process(_delta: float) -> void:
	_target = null
	if _wanted or not _in_control():
		return
	var camera := actor.camera_3d as Camera3D
	# 第一处实体碰撞就截止。自己的马不遮挡准星，友军和墙体会遮挡。
	var center := get_viewport_rect().size*.5
	_ray.from = camera.project_ray_origin(center)
	_ray.to = _ray.from + camera.project_ray_normal(center)*150.0
	_ray.exclude = Trace.exclusions(actor)
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(_ray)
	var body := Trace.recipient(hit.collider) if not hit.is_empty() else null
	if is_instance_valid(body) and body.is_visible_in_tree() and Trace.foe(actor,body) \
			and body.has_method("sight_name") and not body.is_dead():
		_target = body


func record(title: String, amount: float, down: bool, stunned: bool, mount: bool) -> void:
	if amount<=0 or not _in_control():
		return
	hits.push_front({"title":title,"amount":maxi(1,roundi(amount)),"down":down,
			"stunned":stunned,"mount":mount,"age":0.0,"lift":0.0})
	if hits.size()>ROWS:
		hits.pop_back()
	queue_redraw()


func _process(delta: float) -> void:
	if not _in_control():
		clear()
		return
	var dirty := false
	if _wanted and _alpha<1.0:
		_alpha = 1.0 if Ink.reduced_motion else minf(1.0,_alpha+delta*11)
		verb.modulate.a = _alpha
		dirty = true
	var seen: bool = not _wanted and is_instance_valid(_target) and not _target.is_dead()
	var title := str(_target.sight_name()) if seen else ""
	var a := move_toward(_target_alpha,1.0 if seen else 0.0,delta*9)
	if _wanted or Ink.reduced_motion:
		a = 1.0 if seen else 0.0
	if a!=_target_alpha or (seen and target_name!=title):
		_target_alpha = a
		if seen or a==0:
			target_name = title
		dirty = true
	if not hits.is_empty():
		for i in hits.size():
			var row := hits[i]
			row.age += delta
			row.lift = float(i) if Ink.reduced_motion else lerpf(row.lift,float(i),1.0-exp(-23*delta))
		while not hits.is_empty() and hits.back().age>=LIFE:
			hits.pop_back()
		dirty = true
	if dirty:
		queue_redraw()


func _width(s: String, px: int, face := "script") -> float:
	return Ink.font(face).get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,maxi(11,roundi(px*_k))).x


func _word(s: String, p: Vector2, px: int, color: Color, face := "script", outline := true) -> void:
	var font := Ink.font(face)
	var em := maxi(11,roundi(px*_k))
	var base := (p+Vector2(-_width(s,px,face)*.5,(font.get_ascent(em)-font.get_descent(em))*.5)).round()
	if outline:
		draw_string_outline(font,base,s,HORIZONTAL_ALIGNMENT_LEFT,-1,em,maxi(3,roundi(4*_k)),Color(SHADOW,color.a*.9))
	draw_string(font,base,s,HORIZONTAL_ALIGNMENT_LEFT,-1,em,color)


func _draw() -> void:
	var x := size.x*.5
	if _wanted:
		draw_rect(_key_rect.grow(1.5*_k),Color(SHADOW,_alpha*.93))
		draw_rect(_key_rect,Color("fbf8f1",_alpha))
		draw_rect(_key_rect.grow(-1),Color("c6bca9",_alpha),false,1.)
		_word(_key,_key_rect.get_center(),15,Color("161411",_alpha),"body",false)
		_word(subject,Vector2(x,_subject_y),21,Color(PAPER,_alpha))
	elif _target_alpha>0:
		_word(target_name,Vector2(x,_subject_y-22*_k),20,Color(PAPER,_target_alpha))
	var y := _subject_y-65*_k
	for row in hits:
		_report(row,Vector2(x,y-31*_k*float(row.lift)))


func _report(row: Dictionary, p: Vector2) -> void:
	var age := float(row.age)
	var a := 1.0-smoothstep(LIFE-.55,LIFE,age)
	if not Ink.reduced_motion:
		a *= smoothstep(0.0,.08,age)
		p.y += 5*_k*(1.-smoothstep(0.0,.16,age))
	var n := str(row.amount)
	var label: String = row.title if row.down else "点伤害输出"
	var icon: bool = row.down or row.mount
	var number_w := _width(n,23,"body")
	var text_w := _width(label,17)
	var width := number_w+text_w+(31 if icon else 7)*_k
	# 两端收笔的半透明墨带，长度随名字变化。
	var pts := PackedVector2Array()
	var tones := PackedColorArray()
	for i in 5:
		var u := (i-2)*.5
		var at := p+Vector2.RIGHT*(width*.5+40*_k)*u
		var h := (14-4*absf(u))*_k
		pts.append(at+Vector2(0,-h))
		pts.insert(0,at+Vector2(0,h))
		var shade := Color("100f0d",a*[0.,.58,.76,.58,0.][i])
		tones.append(shade)
		tones.insert(0,shade)
	draw_polygon(pts,tones)
	_word(n,p+Vector2.LEFT*(width-number_w)*.5,23,Color(Color.WHITE,a),"body")
	_word(label,p+Vector2.RIGHT*(width-text_w)*.5,17,Color(PAPER,a))
	if icon:
		var at := p+Vector2.RIGHT*(number_w-width*.5+15*_k)
		_emblem(at,a,row.down,row.stunned)


func _emblem(p: Vector2, alpha: float, down: bool, stunned: bool) -> void:
	var tone := Color("f5e6cb" if stunned or not down else "eb4933",alpha)
	var dark := Color("251612",alpha)
	draw_set_transform(p,0,Vector2.ONE*_k)
	if down:
		draw_circle(Vector2(0,-1.5),7.3,tone,true,-1,true)
		draw_rect(Rect2(-4,1,8,7),tone)
		for side in [-1,1]:
			draw_circle(Vector2(3*side,-1),1.95,dark,true,-1,true)
			draw_line(Vector2(side*1.5,5),Vector2(side*1.5,8),dark,1.,true)
		draw_circle(Vector2(0,2.5),1.1,dark,true,-1,true)
	else:
		draw_colored_polygon(PackedVector2Array([Vector2(-7,8),Vector2(-4,-4),Vector2(2,-9),Vector2(2,-5),Vector2(8,1),Vector2(6,4),Vector2(0,2),Vector2(1,8)]),tone)
		draw_circle(Vector2(2,-2),1.1,dark)
	draw_set_transform(Vector2.ZERO)
