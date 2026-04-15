extends RefCounted
class_name EquipmentCatalog

const ITEMS: Dictionary = {
	"iron_sword": {
		"id": "iron_sword",
		"name": "铁剑",
		"price": 1,
		"desc": "基础近战武器，提高攻击",
		"slot": "weapon",
		"icon": "res://picture/武器.png",
		"bonus": {"attack": 8.0}
	},
	"iron_armor": {
		"id": "iron_armor",
		"name": "铁甲",
		"price": 1,
		"desc": "基础护甲，增加防御",
		"slot": "armor",
		"icon": "res://picture/护甲.png",
		"bonus": {"defense": 6.0}
	},
	"stamina_ring": {
		"id": "stamina_ring",
		"name": "耐力戒指",
		"price": 1,
		"desc": "增加耐力上限",
		"slot": "ring",
		"icon": "res://picture/饰品.png",
		"bonus": {"max_stamina": 20.0}
	}
}

static func get_item(item_id: String) -> Dictionary:
	if not ITEMS.has(item_id):
		return {}
	return (ITEMS[item_id] as Dictionary).duplicate(true)

static func get_items(item_ids: PackedStringArray) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for item_id in item_ids:
		var cfg: Dictionary = get_item(item_id)
		if cfg.is_empty():
			continue
		out.append(cfg)
	return out

static func get_icon(item_id: String) -> Texture2D:
	var cfg: Dictionary = get_item(item_id)
	if cfg.is_empty():
		return null
	var path: String = str(cfg.get("icon", ""))
	if path.is_empty():
		return null
	var tex: Variant = load(path)
	if tex is Texture2D:
		return tex
	return null

static func get_forged_bonus(item_id: String, forge_level: int) -> Dictionary:
	var cfg := get_item(item_id)
	var base: Dictionary = cfg.get("bonus", {})
	var mul := pow(1.1, float(forge_level))
	var out: Dictionary = {}
	for k in base.keys():
		out[k] = float(base[k]) * mul
	return out
