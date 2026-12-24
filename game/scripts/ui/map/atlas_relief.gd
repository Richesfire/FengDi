extends RefCounted
## 停止平移后只在视野内采样实景高程。保留小幅移动余量，过时的结果不贴回新地点。
const TG := preload("res://scripts/terrain/terrain_gen.gd")
var _job := -1
var _sample := PackedFloat32Array()
var _world := Rect2()
var _patch := Rect2()
var _shown := Rect2()
var _px := Vector2i.ZERO
var _quiet := 0.0
var _fade := 0.0
var texture: ImageTexture

func _row(y: int) -> void:
	var lat := 90.0-180.0*(_patch.position.y+_patch.size.y*(float(y)+.5)/_px.y)
	for x in _px.x:
		var lon := 360.0*(_patch.position.x+_patch.size.x*(float(x)+.5)/_px.x)-180.0
		_sample[y*_px.x+x] = TG._features_only(TG.base_height(lon,lat),lon,lat)

func finish() -> void:
	if _job>=0:
		WorkerThreadPool.wait_for_group_task_completion(_job)
		_job=-1

func _fits(rect: Rect2) -> bool:
	return rect.grow(.0000001).encloses(_world.intersection(Rect2(0,0,1,1))) and rect.size.x < _world.size.x*1.85

func tick(mat: ShaderMaterial, center: Vector2, scale: float, view: Vector2, zoom: float, dt: float) -> void:
	var size := view/scale/Vector2(360,180)
	var focus := Vector2((center.x+180)/360,(90-center.y)/180)
	var visible := Rect2(focus-size*.5,size)
	if _world!=visible:
		_world=visible
		_quiet=0
	_quiet+=dt
	if _job>=0 and WorkerThreadPool.is_group_task_completed(_job):
		finish()
		if _fits(_patch) and zoom>=55:
			var im := Image.create_from_data(_px.x,_px.y,false,Image.FORMAT_RF,_sample.to_byte_array())
			texture = ImageTexture.create_from_image(im)
			_shown=_patch
			_fade=0
			mat.set_shader_parameter("detail_tex",texture)
			mat.set_shader_parameter("detail_org",_patch.position)
			mat.set_shader_parameter("detail_span",_patch.size)
	if zoom<55 or not _fits(_shown):
		if _fade>0:mat.set_shader_parameter("detail_on",0.)
		_fade=0
	else:
		if _fade<1.0:
			_fade=minf(1,_fade+dt*4)
			mat.set_shader_parameter("detail_on",_fade)
		return
	if zoom<55 or _quiet<.18 or _job>=0:return
	_patch=Rect2(focus-size*.605,size*1.21).intersection(Rect2(0,0,1,1))
	_px=Vector2i(480,clampi(roundi(480*view.y/view.x),140,432))
	_sample.resize(_px.x*_px.y)
	# 只读已加载高程与山体。城内整地和近场碰撞会懒建可变索引，不可从绘图线程访问。
	TG.ensure_loaded()
	_job=WorkerThreadPool.add_group_task(_row,_px.y,3,false,"舆图山势")
