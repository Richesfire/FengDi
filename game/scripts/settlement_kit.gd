extends RefCounted
## 定居点"配件包"：按**文化**（不是逐个势力）定义城墙/屋顶/房屋/塔楼的样式，
## 组合时只需要 culture + tier + seed 就能长出一座城。
##
## 设计原则（用户 2026-11-29 定）：
##   没必要每座城单独设计 —— 每个文化一套配件，按 tier 换尺寸、按 seed 换组合。
##   以后甘做了汉式/希腊式构件，只要替换这里的 mesh 来源即可。

## 文化分组：势力名 → culture
const FACTION_CULTURE := {
	"秦": "cn_plain", "楚": "cn_plain", "齐": "cn_plain", "燕": "cn_plain",
	"赵": "cn_plain", "韩": "cn_plain", "魏": "cn_plain", "周": "cn_plain",
	"西域诸国": "cn_west", "楼兰": "cn_west", "龟兹": "cn_west",
	"大宛": "cn_west", "疏勒": "cn_west",
	"匈奴": "steppe", "月氏": "steppe", "乌孙": "steppe",
	"帕提亚": "west", "巴克特里亚": "west", "塞琉古": "west", "纳巴泰": "west",
	"托勒密埃及": "med", "马其顿": "med", "罗马": "med", "迦太基": "med",
	"希腊城邦": "med", "凯尔特": "med", "努米底亚": "med",
	"孔雀": "india", "巽伽": "india",
	"箕氏朝鲜": "cn_plain", "越": "cn_plain", "滇": "cn_plain",
}

## 每种文化的外观参数
const KITS := {
	"cn_plain": {                                  # 中原：夯土墙 + 灰瓦坡顶 + 木构
		"wall_color": Color(0.55, 0.49, 0.38), "wall_rough": 0.96,
		"wall_h": 11.0, "wall_t": 12.0,
		"merlon": true, "merlon_color": Color(0.52, 0.46, 0.36),
		"roof_color": Color(0.30, 0.30, 0.31), "roof_style": "pitched",
		"bld_color": Color(0.62, 0.55, 0.42),
		"road_color": Color(0.30, 0.27, 0.22),
		"ground_color": Color(0.48, 0.44, 0.34),
		"palace_color": Color(0.45, 0.37, 0.30),
		"tower": "square",
		"shape": "rect", "gates": 2,
	},
	"cn_west": {                                   # 西域绿洲：土坯 + 平顶 + 厚墙
		"wall_color": Color(0.62, 0.52, 0.38), "wall_rough": 0.98,
		"wall_h": 9.0, "wall_t": 14.0,
		"merlon": true, "merlon_color": Color(0.58, 0.48, 0.35),
		"roof_color": Color(0.56, 0.47, 0.34), "roof_style": "flat",
		"bld_color": Color(0.68, 0.57, 0.41),
		"road_color": Color(0.52, 0.44, 0.32),
		"ground_color": Color(0.62, 0.52, 0.38),
		"palace_color": Color(0.58, 0.47, 0.34),
		"tower": "round",
		"shape": "rect", "gates": 2,
	},
	"steppe": {                                    # 草原：木栅 + 毡帐 + 土台
		"wall_color": Color(0.40, 0.33, 0.24), "wall_rough": 1.0,
		"wall_h": 4.5, "wall_t": 3.0,
		"merlon": false, "merlon_color": Color(0.40, 0.33, 0.24),
		"roof_color": Color(0.55, 0.50, 0.42), "roof_style": "tent",
		"bld_color": Color(0.60, 0.55, 0.45),
		"road_color": Color(0.42, 0.36, 0.26),
		"ground_color": Color(0.52, 0.47, 0.33),
		"palace_color": Color(0.44, 0.38, 0.28),
		"tower": "none",
		"shape": "round", "gates": 1,
	},
	"west": {                                      # 波斯/两河：土坯砖 + 平顶 + 圆塔
		"wall_color": Color(0.66, 0.56, 0.42), "wall_rough": 0.97,
		"wall_h": 12.0, "wall_t": 15.0,
		"merlon": true, "merlon_color": Color(0.62, 0.52, 0.38),
		"roof_color": Color(0.60, 0.50, 0.36), "roof_style": "flat",
		"bld_color": Color(0.72, 0.62, 0.46),
		"road_color": Color(0.55, 0.47, 0.34),
		"ground_color": Color(0.66, 0.56, 0.42),
		"palace_color": Color(0.62, 0.50, 0.36),
		"tower": "round",
		"shape": "rect", "gates": 2,
	},
	"med": {                                       # 地中海：石墙 + 红瓦 + 方塔
		"wall_color": Color(0.62, 0.60, 0.55), "wall_rough": 0.92,
		"wall_h": 10.0, "wall_t": 10.0,
		"merlon": true, "merlon_color": Color(0.58, 0.56, 0.51),
		"roof_color": Color(0.58, 0.31, 0.22), "roof_style": "pitched",
		"bld_color": Color(0.78, 0.73, 0.63),
		"road_color": Color(0.55, 0.52, 0.47),
		"ground_color": Color(0.62, 0.58, 0.49),
		"palace_color": Color(0.72, 0.66, 0.55),
		"tower": "square",
		"shape": "rect", "gates": 2,
	},
	"india": {                                     # 印度：石砌 + 平顶 + 阶梯塔
		"wall_color": Color(0.60, 0.52, 0.40), "wall_rough": 0.95,
		"wall_h": 10.0, "wall_t": 12.0,
		"merlon": true, "merlon_color": Color(0.56, 0.48, 0.37),
		"roof_color": Color(0.54, 0.45, 0.34), "roof_style": "flat",
		"bld_color": Color(0.70, 0.60, 0.44),
		"road_color": Color(0.50, 0.43, 0.32),
		"ground_color": Color(0.58, 0.50, 0.38),
		"palace_color": Color(0.64, 0.54, 0.40),
		"tower": "square",
		"shape": "rect", "gates": 2,
	},
}


static func culture_of(faction: String) -> String:
	return str(FACTION_CULTURE.get(faction, "cn_plain"))


static func kit_of(faction: String) -> Dictionary:
	return KITS.get(culture_of(faction), KITS["cn_plain"])


## 按等级给"尺度"：都 > 城 > 县治
static func tier_scale(kind: String) -> Dictionary:
	match kind:
		"都":
			return {"half": 760.0, "blocks": 9, "wall_scale": 1.0, "palace": true, "houses": 320}
		"城":
			return {"half": 420.0, "blocks": 7, "wall_scale": 0.85, "palace": false, "houses": 170}
		_:
			return {"half": 190.0, "blocks": 5, "wall_scale": 0.55, "palace": false, "houses": 55}
