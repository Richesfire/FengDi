extends RefCounted
## 人物存档只保存可移植的造型参数。不把模型数据、节点或按键存进战役。
const SHAPES := ["脸宽","颧骨","下颌","下巴长短","眉峰","眼距","眼尾","鼻梁","鼻尖","嘴宽","嘴角"]
const KNOTS := ["束髻","后绾","高髻","武髻","收髻"]
const BEARDS := ["净面","短髭","颔须","长髯"]
const SKINS := ["ffffff","f7e8dc","efcbb3","d2ab8f","b69179","967360"]
const HAIR := ["ffffff","726661","d39f77","f7c697","a78d83","c1b3ac"]
const INKS := ["191c1e","53332c","773129","992f26","b85832","c89247","edcc82","e6d9b9","e8e5dc",
	"263139","3b4847","224044","395d58","575438","757746","31445a","485b78","4d3453"]
const MARKS := ["玄鸟","长铍","重山","辟邪","连弩","日轮","云雷","狼牙","虎首","飞廉","九垒","金乌",
	"双戈","长风","青铜","灵龟","白羽","麋鹿","天枢","岐水","重门","蟠螭","菱花","龙角"]
const STANDARD := {"mark":0,"field":3,"ink":6,"scale":88}


static func face() -> Dictionary:
	var state := {"skin":0,"hair":0,"knot":0,"beard":0}
	for key in SHAPES:
		state[key] = 0
	return state


static func initial() -> Dictionary:
	return {"face":face(),"flag":STANDARD.duplicate()}


static func _limits(key: String) -> Vector2i:
	match key:
		"skin": return Vector2i(0,SKINS.size()-1)
		"hair": return Vector2i(0,HAIR.size()-1)
		"knot": return Vector2i(0,KNOTS.size()-1)
		"beard": return Vector2i(0,BEARDS.size()-1)
		"mark": return Vector2i(0,MARKS.size()-1)
		"field","ink": return Vector2i(0,INKS.size()-1)
		"scale": return Vector2i(56,100)
	return Vector2i(-100,100)


static func checked(input: Variant) -> Dictionary:
	var out := initial()
	if not input is Dictionary:
		return {}
	for section: String in out:
		if not input.get(section) is Dictionary:
			return {}
		for key: String in out[section]:
			var value: Variant = input[section].get(key)
			var bounds := _limits(key)
			if not (value is int or value is float) or not is_finite(value) or value!=int(value) or value<bounds.x or value>bounds.y:
				return {}
			out[section][key] = int(value)
	return out


## 无主的民间队伍也有稳定的队旗，所属国家由实际归属确定。
static func banner(nation: String) -> Dictionary:
	const HISTORIC := {
		"秦":[0,0,3], "楚":[11,3,6], "汉":[12,4,0], "齐":[15,12,7],
		"赵":[21,9,8], "魏":[2,5,1], "燕":[16,15,8], "韩":[20,13,6]
	}
	var seed_: int = hash(nation)
	var colors: Array = HISTORIC.get(nation,[posmod(seed_,MARKS.size()),[0,1,2,3,9,11,13,15,17][posmod(seed_>>5,9)],6+posmod(seed_>>9,3)])
	return {"mark":colors[0],"field":colors[1],"ink":colors[2],"scale":90}
