extends Node

signal gold_changed(new_value: int)
signal item_changed(item_id: String, new_value: int)
signal equipment_changed(slot: String, item_id: String)

signal forge_changed(item_id: String, level: int)

var forge_levels: Dictionary = {} # {"iron_sword": 2}

var gold: int = 1000
var items: Dictionary = {}
var item_order: PackedStringArray = [] # 购买顺序
var equipped: Dictionary = {           # 当前穿戴
	"weapon": "",
	"armor": "",
	"ring": ""
}

func add_gold(amount: int) -> void:
	if amount <= 0:
		return
	gold += amount
	add_item("coin", amount)
	gold_changed.emit(gold)

func spend_gold(amount: int) -> bool:
	if amount <= 0:
		return true
	if gold < amount:
		return false
	gold -= amount
	add_item("coin", -amount)
	gold_changed.emit(gold)
	return true

func add_item(item_id: String, delta: int = 1) -> void:
	if delta == 0:
		return
	_add_item(item_id, delta)

func get_item_count(item_id: String) -> int:
	return int(items.get(item_id, 0))

func has_item(item_id: String) -> bool:
	return get_item_count(item_id) > 0

func equip_item(item_id: String) -> Dictionary:
	var result := {"ok": false, "message": "穿戴失败"}

	if not has_item(item_id):
		result["message"] = "你还没有这个装备"
		return result

	var cfg: Dictionary = EquipmentCatalog.get_item(item_id)
	if cfg.is_empty():
		result["message"] = "装备配置不存在"
		return result

	var slot: String = str(cfg.get("slot", ""))
	if slot.is_empty():
		result["message"] = "装备槽位配置错误"
		return result

	equipped[slot] = item_id
	equipment_changed.emit(slot, item_id)

	result["ok"] = true
	result["message"] = "已穿戴：%s" % str(cfg.get("name", item_id))
	return result

func _add_item(item_id: String, delta: int) -> void:
	var old_value: int = int(items.get(item_id, 0))
	var new_value: int = max(0, old_value + delta)
	items[item_id] = new_value

	# 首次获得时记录顺序（coin 不进背包显示顺序）
	if old_value <= 0 and new_value > 0 and item_id != "coin":
		if not item_order.has(item_id):
			item_order.append(item_id)

	item_changed.emit(item_id, new_value)

func unequip_slot(slot: String) -> Dictionary:
	var result := {"ok": false, "message": "脱下失败", "item_id": ""}

	if not equipped.has(slot):
		result["message"] = "无效槽位"
		return result

	var item_id: String = str(equipped.get(slot, ""))
	if item_id.is_empty():
		result["message"] = "该槽位没有装备"
		return result

	equipped[slot] = ""
	equipment_changed.emit(slot, "")

	result["ok"] = true
	result["message"] = "已脱下"
	result["item_id"] = item_id
	return result

func get_forge_level(item_id: String) -> int:
	return int(forge_levels.get(item_id, 0))

func get_forge_success_rate(item_id: String) -> float:
	var lv := get_forge_level(item_id)
	return clampf(100.0 - lv * 10.0, 10.0, 100.0)

func get_forge_cost(item_id: String) -> int:
	var lv: int = max(0, get_forge_level(item_id))
	var cost: int = 1 << lv
	return min(cost, 1_000) # 示例上限，自行调整

func get_owned_weapons() -> PackedStringArray:
	var out: PackedStringArray = []
	for item_id in item_order:
		if get_item_count(item_id) <= 0:
			continue
		var cfg := EquipmentCatalog.get_item(item_id)
		if str(cfg.get("slot", "")) == "weapon":
			out.append(item_id)
	return out

func try_forge_weapon(item_id: String) -> Dictionary:
	var result := {"ok": false, "message": "锻造失败", "success": false}

	if get_item_count(item_id) <= 0:
		result["message"] = "未拥有该武器"
		return result

	var cost := get_forge_cost(item_id)
	if not spend_gold(cost):
		result["message"] = "金币不足"
		return result

	var rate := get_forge_success_rate(item_id)
	var roll := randf() * 100.0
	if roll <= rate:
		var lv := get_forge_level(item_id) + 1
		forge_levels[item_id] = lv
		forge_changed.emit(item_id, lv)
		result["ok"] = true
		result["success"] = true
		result["message"] = "锻造成功，强化 +%d" % lv
	else:
		result["ok"] = true
		result["success"] = false
		result["message"] = "锻造失败"

	return result

func get_owned_equipment() -> PackedStringArray:
	var out: PackedStringArray = []
	for item_id in item_order:
		if get_item_count(item_id) <= 0:
			continue
		var cfg: Dictionary = EquipmentCatalog.get_item(item_id)
		var slot: String = str(cfg.get("slot", ""))
		if slot in ["weapon", "armor", "ring"]:
			out.append(item_id)
	return out
