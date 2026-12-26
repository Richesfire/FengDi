extends RefCounted
## 字典顺序就是设置里的试听顺序。文件使用稳定的 ID，中文标题只供展示。
const TRACKS := {
	"title": ["万里河山", "主菜单"],
	"morning": ["山河初晴", "晨光与人家"],
	"plain": ["长风过野", "平原与旷野"],
	"forest": ["深林幽径", "山林"],
	"river": ["渭水悠悠", "河岸与聚落"],
	"mountain": ["群山无尽", "高山与远岭"],
	"road": ["古道行人", "旅途"],
	"dusk": ["关山暮色", "黄昏"],
	"night": ["秦关孤影", "夜行"],
	"town": ["坊巷晨烟", "街巷与集市"],
	"march": ["天下未定", "率军行进"],
	"alert": ["玄旗欲动", "追兵与围城"],
	"skirmish": ["短兵相接", "遭遇战"],
	"host": ["千军破阵", "大规模交战"],
	"victory": ["收旗", "得胜"],
	"loss": ["残照", "败退"],
	"lament": ["山河将暮", "战败后停留"]
}
const LOOPS := ["title", "skirmish", "host"]
const POOLS := {
	"morning": ["morning", "river", "plain", "road"],
	"plain": ["plain", "road", "morning", "mountain"],
	"forest": ["forest", "road", "river", "morning"],
	"river": ["river", "forest", "morning", "road"],
	"mountain": ["mountain", "road", "plain", "forest"],
	"dusk": ["dusk", "road", "river", "night"],
	"night": ["night", "forest", "road", "dusk"],
	"town": ["town", "river", "morning", "dusk", "road"],
	"town_night": ["dusk", "night", "river", "forest"],
	"march": ["march", "plain", "mountain", "road"],
}


static func path(id: String) -> String:
	return "res://assets/music/" + id + ".ogg"


static func preview_spec(spec: Dictionary) -> Dictionary:
	var ids := [""]
	var labels := ["随场景播放"]
	for id: String in TRACKS:
		ids.append(id)
		labels.append(TRACKS[id][0])
	return spec.merged({"choices":ids, "labels":labels})


static func gap_seconds(spacing: int, rng: RandomNumberGenerator) -> float:
	match spacing:
		0: return 0.0
		2: return rng.randf_range(95.0, 155.0)
		_: return rng.randf_range(35.0, 75.0)


# 第一首贴合眼前地貌，此后不连播最近两首。独立随机源不会扰动战斗或世界生成。
static func choose(place: String, recent: Array[String], unavailable: Dictionary,
		rng: RandomNumberGenerator, prefer_first: bool) -> String:
	var pool: Array = POOLS.get(place, [place])
	var choices: Array[String] = []
	for id: String in pool:
		if unavailable.has(id):
			continue
		if id not in recent:
			if prefer_first and id == pool[0]:
				return id
			choices.append(id)
	if not choices.is_empty():
		return choices[rng.randi_range(0, choices.size()-1)]
	for id: String in recent:
		if id in pool and not unavailable.has(id):
			return id
	return ""
