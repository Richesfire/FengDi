extends RefCounted
## 复用模型的武器也复用该模型的图标。切换动作或握法不改变物品外形。
const Profile := preload("res://action/scripts/carry_profile.gd")
const Palace := preload("res://scripts/ui/common/palace_ui.gd")
const Weapons := preload("res://assets/carry/icons.res")
const QinWeapons := preload("res://assets/carry/qin_icons.res")
const LegacyWeapons := preload("res://assets/carry/legacy_icons.res")
const Armor := preload("res://assets/actors/armor_icons.res")
const Goods := preload("res://assets/carry/qin_goods_icons.res")
const INDIVIDUAL := {"w_crossbow_t1":preload("res://assets/carry/icons/w_crossbow_t1.res")}


static func texture(id: String) -> Texture2D:
	if Armor.has_animation(id):
		return Armor.get_frame_texture(id, 0)
	if Goods.has_animation(id):
		return Goods.get_frame_texture(id, 0)
	var model := Profile.model(id)
	if QinWeapons.has_animation(model):
		return QinWeapons.get_frame_texture(model, 0)
	if LegacyWeapons.has_animation(model):
		return LegacyWeapons.get_frame_texture(model, 0)
	if INDIVIDUAL.has(model):
		return INDIVIDUAL[model]
	match model:
		"w_polearm_t1": return Palace.art("weapon_polearm")
		"w_lance_t1": return Palace.art("weapon_lance")
	if model.begins_with("w_spear_"):
		return Palace.art("weapon_pole")
	return Weapons.get_frame_texture(model, 0) if Weapons.has_animation(model) else null
