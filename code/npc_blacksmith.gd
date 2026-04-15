extends Node3D

@export var npc_name: String = "铁匠"
@export var talk_distance: float = 3.2
@export var interaction_options: PackedStringArray = ["商店", "锻造"]
@export var shop_item_ids: PackedStringArray = ["iron_sword", "iron_armor", "stamina_ring"]
@export var forge_locked_tip: String = "锻造功能暂未开放。"

func _ready() -> void:
	add_to_group("npc")

func has_blacksmith_menu() -> bool:
	return true

func get_blacksmith_options() -> PackedStringArray:
	return interaction_options

func get_shop_items() -> Array[Dictionary]:
	return EquipmentCatalog.get_items(shop_item_ids)

func buy_item(item_id: String) -> Dictionary:
	var result: Dictionary = {
		"ok": false,
		"message": "购买失败"
	}

	var cfg: Dictionary = EquipmentCatalog.get_item(item_id)
	if cfg.is_empty():
		result["message"] = "商品不存在"
		return result

	var game_state: Node = get_node_or_null("/root/GameState")
	if game_state == null:
		result["message"] = "未找到 GameState"
		return result

	var already_owned: bool = false
	if game_state.has_method("get_item_count"):
		already_owned = int(game_state.call("get_item_count", item_id)) > 0
	if already_owned:
		result["message"] = "你已拥有该装备"
		return result

	var price: int = int(cfg.get("price", 0))
	var success_spend: bool = false
	if game_state.has_method("spend_gold"):
		success_spend = bool(game_state.call("spend_gold", price))
	if not success_spend:
		result["message"] = "金币不足"
		return result

	if game_state.has_method("add_item"):
		game_state.call("add_item", item_id, 1)

	result["ok"] = true
	result["message"] = "购买成功：%s" % str(cfg.get("name", "装备"))
	result["item"] = cfg
	return result
