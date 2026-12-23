extends Control
const Keys := preload("res://scripts/input/bindings.gd")
## 战后短笺只读一次结算的结果，不暂停野外、不拦截任何按键。完整记录在行军日志。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Field := preload("res://scripts/ui/common/field_ink.gd")
const LIFETIME := 13.0
var report := {}
var _age := 0.0
var _hint := ""
var _pending := 0
var _sale := 0


func _ready() -> void:
	name = "BattleBrief"
	mouse_filter = MOUSE_FILTER_IGNORE
	size = Vector2(404,220)
	hide()


func clear() -> void:
	report = {}
	hide()


func present(outcome: Dictionary, money: int, first_cost: int) -> void:
	report = outcome
	_age = 0.0
	_pending = report.loot.size()
	_sale = report.value
	_hint = "长按 %s　·　信息中可回看战报"%Keys.caption("wheel")
	if money < first_cost:
		_hint = "缺盘缠可进城按 %s 接驿书"%Keys.caption("post")
	elif report.wounded > 0:
		_hint = "脱战后按 %s 养伤，伤兵加快归队"%Keys.caption("wait")
	elif report.ready > 0:
		_hint = "铁匠铺打造军装后可配发升阶"
	elif report.captured > 0 or report.missing != "":
		_hint = "进城后按 %s，前往俘虏名册"%Keys.caption("troops")
	elif report.lost > 0:
		_hint = "进城后在城镇名录中找应募者"
	queue_redraw()
	step(0.0,false)


func refresh_stock(stock: Dictionary) -> void:
	if _pending <= 0 or report.is_empty():
		return
	var previous := _pending
	_pending = 0
	_sale = 0
	for piece: Dictionary in report.loot:
		if stock.has(piece.key):
			_pending += 1
			_sale += int(piece.sell)
	if _pending != previous:
		queue_redraw()


func step(delta: float, hidden: bool) -> void:
	if report.is_empty():
		return
	if hidden:
		hide()
		return
	_age += delta
	if _age >= LIFETIME:
		clear()
		return
	var view := get_viewport_rect().size
	var k := clampf(minf(view.x/1250.0,view.y/740.0),.72,1.2)
	var enter := 1.0 if Ink.reduced_motion else ease(clampf(_age/.25,0.0,1.0),.3)
	scale = Vector2.ONE*k
	position = Vector2((22.0-15.0*(1.0-enter))*k,clampf(view.y*.135,70,155)).round()
	modulate.a = enter*clampf((LIFETIME-_age)/.8,0.0,1.0)
	show()


func _draw() -> void:
	if report.is_empty():
		return
	var r := report
	var accent := Color("a9ccb0") if r.won else Color("eba484")
	var title: String = {"victory":"得 胜","defeat":"败 退","retreat":"撤 军","rout":"溃 退"}[r.result]
	Field.fade(self,Rect2(0,0,404,220),Color("101b1afa"),Color("151b19db"))
	draw_rect(Rect2(0,0,3,220),Ink.BRASS if r.won else Field.EMBER)
	Ink.rule(self,Vector2(3,0),Vector2(404,0),.9)
	Ink.rule(self,Vector2(3,220),Vector2(404,220),.6)
	Field.seal(self,Vector2(18,14),"战报",.9)
	Ink.text(self,title,Vector2(55,35),30,Ink.PAPER,"script")
	Ink.text(self,"对阵%s　·　敌 %d 人" % [r.enemy,r.foes],Vector2(157,37),16,Ink.MUTED,"serif",HORIZONTAL_ALIGNMENT_RIGHT,224)
	Ink.rule(self,Vector2(20,70),Vector2(382,70),.52)
	Ink.text(self,"军资  +%d 钱" % r.money,Vector2(21,92),18,accent,"serif")
	Ink.text(self,"士气 %+d　·　俘获 %d" % [r.morale,r.captured],Vector2(195,92),16,Ink.TEXT,"body",HORIZONTAL_ALIGNMENT_RIGHT,187)
	Ink.text(self,"阵亡 %d　 负伤 %d　 失陷 %d" % [r.lost,r.wounded,0 if r.missing=="" else 1],Vector2(21,122),16,Ink.PAPER)
	Ink.text(self,"历练 +%d" % r.xp,Vector2(282,122),16,Ink.GOLD,"body",HORIZONTAL_ALIGNMENT_RIGHT,100)
	var info := "待补军装与兵员约 %d 钱" % r.refit if r.refit>0 else "伤亡与收支已记入行军日志"
	if _pending>0:
		var what := "遗落 %d 件" % _pending
		if r.loot.size() == 1 and r.loot[0].name.length() <= 10:
			what = r.loot[0].name
		info = "%s 拾取　·　%s，估价 %d 钱" % [Keys.caption("interact"),what,_sale]
	elif r.dropped:
		info = "已拾取　·　到市集卖出可得约 %d 钱" % r.value
	Ink.text(self,info,Vector2(21,153),16,Ink.GOLD)
	Ink.rule(self,Vector2(20,176),Vector2(382,176),.45)
	Ink.text(self,_hint,Vector2(21,198),15,Ink.MUTED)
