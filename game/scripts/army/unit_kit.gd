extends RefCounted
## 野战、名录和战后缴获都从这一处确定兵器。查配装时不创建角色节点。
const Profile := preload("res://action/scripts/carry_profile.gd")
const Shot := preload("res://action/scripts/shot_cycle.gd")


static func issue(spec: Dictionary, individual: bool, slot: int) -> Dictionary:
	var fitted := {} if individual else Profile.issue_for(spec.get("id",""),slot)
	if not fitted.is_empty():
		var ammo_id: String = fitted.quiver if fitted.quiver != "" else fitted.ranged
		return {"main":fitted.weapon, "secondary":fitted.weapon, "shield":fitted.shield,
				"ranged":fitted.ranged, "quiver":fitted.quiver, "ammo":Profile.capacity(ammo_id),
				"wear":fitted.wear, "barding":fitted.get("barding",""),
				"protection":Profile.armor_total(fitted.wear)}
	var title := str(spec.get("name",""))
	var archer := int(spec.get("division",1)) in [2,4]
	var haft := not archer and ("矛" in title or "戈" in title or (not individual and slot % 3 == 1))
	var secondary := "w_spear_t1" if haft else "w_sword_t1"
	var main := str(spec.get("weapon",secondary))
	var ranged := ""
	if Profile.kind(main) in Shot.TYPES:
		ranged = main
		main = secondary
	elif archer or spec.get("ranged","") != "":
		var fallback := "w_crossbow_t1" if "弩" in title or "蹶张" in title else "w_bow_t1"
		if "投矛" in title or "投手" in title:
			fallback = "w_javelin_t1"
		ranged = str(spec.get("ranged",fallback))
	var kind := Profile.kind(ranged)
	archer = kind in Shot.TYPES
	var quiver := Profile.first("arrows",str(spec.get("quiver",""))) if archer and kind != "throw" else ""
	var shield := str(spec.get("shield","w_shield_t1" if int(spec.get("tier",3))>1 and not archer else ""))
	return {"main":main,"secondary":secondary,"shield":shield,"ranged":ranged if archer else "",
			"quiver":quiver,"ammo":Profile.capacity(ranged if kind=="throw" else quiver),
			"wear":uniform(int(spec.get("tier",3)))}


static func arms(kit: Dictionary, mounted: bool) -> Array:
	var weapon := Profile.melee_choice([kit.main,kit.secondary,"w_sword_t1","w_spear_t1","w_greatsword_t1"],mounted)
	var side: String = kit.shield if Profile.kind(kit.shield)=="shield" and Profile.accepts_shield(weapon) else ""
	return [weapon,side,kit.ranged,kit.quiver]


static func uniform(rank: int) -> Dictionary:
	var tier := clampi(rank, 1, 6)
	var set_ := {"身":"qin_body_t%d" % tier, "腿":"qin_boot_t%d" % tier}
	if tier >= 2:
		set_["头"] = "qin_helm_t%d" % tier
		set_["手"] = "qin_arm_t%d" % tier
		set_["内衬"] = "qin_cloth_t%d" % tier
	if tier >= 4:
		set_["肩"] = "qin_shoulder_t%d" % tier
	return set_
