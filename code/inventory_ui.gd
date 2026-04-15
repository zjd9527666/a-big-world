extends Control

@export var toggle_action: StringName = &"inventory_toggle"
@export var gold_label_path: NodePath = NodePath("CenterContainer/PanelContainer/HSplitContainer/RightPanel/VBoxContainer/HBoxContainer/GoldValue")
@export var portrait_path: NodePath = NodePath("CenterContainer/PanelContainer/HSplitContainer/LeftPanel/MarginContainer/TextureRect")
@export var portrait_texture: Texture2D

@export var bag_grid_path: NodePath = NodePath("CenterContainer/PanelContainer/HSplitContainer/RightPanel/VBoxContainer/ScrollContainer/BagGrid")
@export var weapon_slot_path: NodePath = NodePath("CenterContainer/PanelContainer/HSplitContainer/LeftPanel/MarginContainer/VBoxContainer/EquipSlots/WeaponSlot")
@export var armor_slot_path: NodePath = NodePath("CenterContainer/PanelContainer/HSplitContainer/LeftPanel/MarginContainer/VBoxContainer/EquipSlots/ArmorSlot")
@export var ring_slot_path: NodePath = NodePath("CenterContainer/PanelContainer/HSplitContainer/LeftPanel/MarginContainer/VBoxContainer/EquipSlots/AccessorySlot")

@export var hp_text_path: NodePath = NodePath("CenterContainer/PanelContainer/HSplitContainer/LeftPanel/MarginContainer/VBoxContainer/StatusVBox/HPText")
@export var attack_text_path: NodePath = NodePath("CenterContainer/PanelContainer/HSplitContainer/LeftPanel/MarginContainer/VBoxContainer/StatusVBox/AttackText")

@onready var hp_text: Label = get_node_or_null(hp_text_path)
@onready var attack_text: Label = get_node_or_null(attack_text_path)

@onready var gold_label: Label = get_node_or_null(gold_label_path)
@onready var portrait: TextureRect = get_node_or_null(portrait_path)

@onready var bag_grid: GridContainer = get_node_or_null(bag_grid_path)
@onready var weapon_slot: PanelContainer = get_node_or_null(weapon_slot_path)
@onready var armor_slot: PanelContainer = get_node_or_null(armor_slot_path)
@onready var ring_slot: PanelContainer = get_node_or_null(ring_slot_path)

var _bag_slots: Array[Control] = []
var _slot_item_ids: Array[String] = []
var _hover_item_id: String = ""

var _hover_tip_root: PanelContainer
var _hover_tip_icon: TextureRect
var _hover_tip_desc: Label
var _hover_tip_hint: Label

var _opened: bool = false
var _player: Node = null
var _game_state: Node = null

var _hover_source: String = "" # "bag" / "equip"
var _hover_slot: String = ""   # weapon / armor / ring


func _ready() -> void:
	visible = false
	if portrait and portrait_texture:
		portrait.texture = portrait_texture
	_player = get_tree().get_first_node_in_group("player")
	_game_state = get_node_or_null("/root/GameState")

	if _game_state and _game_state.has_signal("gold_changed"):
		_game_state.connect("gold_changed", _on_gold_changed)
	if _game_state and _game_state.has_signal("item_changed"):
		_game_state.connect("item_changed", _on_item_changed)
	if _game_state and _game_state.has_signal("equipment_changed"):
		_game_state.connect("equipment_changed", _on_equipment_changed)
	if _game_state and _game_state.has_signal("forge_changed"):
		_game_state.connect("forge_changed", _on_forge_changed)
	_refresh_all()
	_collect_bag_slots()
	_create_hover_tip()
	_refresh_all()
	_connect_equip_slot_hover()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(toggle_action):
		_opened = not _opened
		visible = _opened
		_set_player_control(not _opened)
		_set_mouse_for_inventory(_opened)
		get_viewport().set_input_as_handled()
		return

	if _opened and event.is_action_pressed("interact"):
		if _hover_source == "bag":
			_try_equip_hover_item()
		elif _hover_source == "equip":
			_try_unequip_hover_item()
		get_viewport().set_input_as_handled()
		return

func _set_mouse_for_inventory(opened: bool) -> void:
	if opened:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		# 常见第三人称/第一人称玩法用 CAPTURED
		# 如果你原来就是完全隐藏可改成 HIDDEN
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _on_gold_changed(_new_value: int) -> void:
	_refresh_all()

func _on_item_changed(_item_id: String, _new_value: int) -> void:
	_refresh_all()

func _refresh_all() -> void:
	if _game_state == null:
		if gold_label:
			gold_label.text = "0"
		return
	
	_refresh_bag_icons()
	_refresh_equipped_icons()

	if gold_label and _game_state.has_method("get"):
		gold_label.text = str(_game_state.get("gold"))
	
	_refresh_player_status_text()
		
func _set_player_control(enable: bool) -> void:
	if _player and _player.has_method("set_control_enabled"):
		_player.call("set_control_enabled", enable)

func _collect_bag_slots() -> void:
	_bag_slots.clear()
	if bag_grid == null:
		return
	for i in range(bag_grid.get_child_count()):
		var c := bag_grid.get_child(i)
		if c is Control:
			var slot := c as Control
			_bag_slots.append(slot)
			slot.mouse_entered.connect(_on_bag_slot_entered.bind(i))
			slot.mouse_exited.connect(_on_bag_slot_exited.bind(i))

func _create_hover_tip() -> void:
	_hover_tip_root = PanelContainer.new()
	_hover_tip_root.visible = false
	_hover_tip_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_tip_root.z_index = 999
	_hover_tip_root.custom_minimum_size = Vector2(220, 0) # 固定宽，动态高
	add_child(_hover_tip_root)

	var root_style := StyleBoxFlat.new()
	root_style.bg_color = Color(0.08, 0.08, 0.08, 0.96)
	root_style.corner_radius_top_left = 6
	root_style.corner_radius_top_right = 6
	root_style.corner_radius_bottom_left = 6
	root_style.corner_radius_bottom_right = 6
	_hover_tip_root.add_theme_stylebox_override("panel", root_style)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	_hover_tip_root.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	margin.add_child(vbox)

	# 顶部图标块
	var icon_box := PanelContainer.new()
	icon_box.custom_minimum_size = Vector2(0, 72)
	icon_box.add_theme_stylebox_override("panel", root_style.duplicate())
	vbox.add_child(icon_box)

	var icon_center := CenterContainer.new()
	icon_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	icon_center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	icon_box.add_child(icon_center)

	_hover_tip_icon = TextureRect.new()
	_hover_tip_icon.custom_minimum_size = Vector2(56, 56)
	_hover_tip_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_hover_tip_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_hover_tip_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_center.add_child(_hover_tip_icon)

	# 中间信息块（不使用 FULL_RECT）
	var info_box := PanelContainer.new()
	info_box.add_theme_stylebox_override("panel", root_style.duplicate())
	vbox.add_child(info_box)

	var info_margin := MarginContainer.new()
	info_margin.add_theme_constant_override("margin_left", 6)
	info_margin.add_theme_constant_override("margin_top", 6)
	info_margin.add_theme_constant_override("margin_right", 6)
	info_margin.add_theme_constant_override("margin_bottom", 6)
	info_box.add_child(info_margin)

	_hover_tip_desc = Label.new()
	_hover_tip_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hover_tip_desc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_tip_desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_margin.add_child(_hover_tip_desc)

	# 底部提示块
	var hint_box := PanelContainer.new()
	hint_box.custom_minimum_size = Vector2(0, 34)
	hint_box.add_theme_stylebox_override("panel", root_style.duplicate())
	vbox.add_child(hint_box)

	var hint_center := CenterContainer.new()
	hint_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint_center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hint_box.add_child(hint_center)

	_hover_tip_hint = Label.new()
	_hover_tip_hint.text = "按F穿戴"
	_hover_tip_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hover_tip_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hover_tip_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_center.add_child(_hover_tip_hint)

func _process(_delta: float) -> void:
	if _hover_tip_root == null:
		return

	if _opened and not _hover_item_id.is_empty():
		_hover_tip_root.visible = true
		var pos := get_local_mouse_position() + Vector2(14, 16)

		# 防止跑出背包面板外（可选）
		var size := _hover_tip_root.size
		var view_size := get_viewport_rect().size
		if pos.x + size.x > view_size.x:
			pos.x = view_size.x - size.x - 8.0
		if pos.y + size.y > view_size.y:
			pos.y = view_size.y - size.y - 8.0

		_hover_tip_root.position = pos
		_refresh_player_status_text()
	else:
		_hover_tip_root.visible = false

func _refresh_bag_icons() -> void:
	_slot_item_ids.clear()
	for i in range(_bag_slots.size()):
		_slot_item_ids.append("")
		_set_slot_icon(_bag_slots[i], null)

	if _game_state == null:
		return

	var order: PackedStringArray = PackedStringArray(_game_state.get("item_order"))
	var write_index: int = 0

	for item_id in order:
		if write_index >= _bag_slots.size():
			break

		if _is_item_equipped(item_id):
			continue

		var count: int = int(_game_state.call("get_item_count", item_id))
		if count <= 0:
			continue

		var icon: Texture2D = EquipmentCatalog.get_icon(item_id)
		_set_slot_icon(_bag_slots[write_index], icon)
		_slot_item_ids[write_index] = item_id
		write_index += 1

	_relayout_hover_tip()
		
func _try_equip_hover_item() -> void:
	if _hover_item_id.is_empty() or _game_state == null:
		return
	if not _game_state.has_method("equip_item"):
		return

	_game_state.call("equip_item", _hover_item_id)
	_refresh_all()

func _refresh_equipped_icons() -> void:
	if _game_state == null:
		return
	var eq: Dictionary = _game_state.get("equipped")

	_set_slot_icon(weapon_slot, EquipmentCatalog.get_icon(str(eq.get("weapon", ""))))
	_set_slot_icon(armor_slot, EquipmentCatalog.get_icon(str(eq.get("armor", ""))))
	_set_slot_icon(ring_slot, EquipmentCatalog.get_icon(str(eq.get("ring", ""))))

func _on_bag_slot_entered(index: int) -> void:
	if index < 0 or index >= _slot_item_ids.size():
		return
	_hover_item_id = _slot_item_ids[index]
	if _hover_item_id.is_empty():
		return

	_hover_source = "bag"
	_hover_slot = ""
	_update_hover_tip_content(_hover_item_id, "按F穿戴")

func _on_bag_slot_exited(_index: int) -> void:
	_hover_item_id = ""
	_hover_source = ""
	_hover_slot = ""
	if _hover_tip_root:
		_hover_tip_root.visible = false

func _set_slot_icon(slot: Control, tex: Texture2D) -> void:
	if slot == null:
		return
	var icon := slot.get_node_or_null("Icon") as TextureRect
	if icon == null:
		icon = TextureRect.new()
		icon.name = "Icon"
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.set_anchors_preset(Control.PRESET_FULL_RECT)
		slot.add_child(icon)
	icon.texture = tex
	icon.visible = tex != null

func _refresh_player_status_text() -> void:
	if _player == null:
		return

	if hp_text and _player.has_method("get_hp_display_data"):
		var hp_data: Dictionary = _player.call("get_hp_display_data")
		var current_hp: int = int(round(float(hp_data.get("current", 0.0))))
		var total_hp: int = int(round(float(hp_data.get("total", 0.0))))
		var hp_bonus: int = int(round(float(hp_data.get("bonus", 0.0))))
		hp_text.text = "血量：%d/%d(+%d)" % [current_hp, total_hp, hp_bonus]

	if attack_text and _player.has_method("get_attack_display_data"):
		var atk_data: Dictionary = _player.call("get_attack_display_data")
		var base_atk: int = int(round(float(atk_data.get("base", 0.0))))
		var atk_bonus: int = int(round(float(atk_data.get("bonus", 0.0))))
		attack_text.text = "攻击：%d(+%d)" % [base_atk, atk_bonus]
		
func _update_hover_tip_content(item_id: String, action_text: String) -> void:
	if item_id.is_empty():
		return

	var cfg: Dictionary = EquipmentCatalog.get_item(item_id)
	var icon: Texture2D = EquipmentCatalog.get_icon(item_id)

	var forge_level: int = _get_forge_level(item_id)
	var name_text: String = _format_item_name_with_level(item_id, cfg)

	# 这里改为强化后的实际属性
	var bonus: Dictionary = EquipmentCatalog.get_forged_bonus(item_id, forge_level)

	var bonus_lines: PackedStringArray = []
	if bonus.has("attack"):
		bonus_lines.append("攻击 +%d" % int(round(float(bonus["attack"]))))
	if bonus.has("defense"):
		bonus_lines.append("防御 +%d" % int(round(float(bonus["defense"]))))
	if bonus.has("max_stamina"):
		bonus_lines.append("耐力上限 +%d" % int(round(float(bonus["max_stamina"]))))
	if bonus.has("max_hp"):
		bonus_lines.append("生命上限 +%d" % int(round(float(bonus["max_hp"]))))

	var desc_text: String = str(cfg.get("desc", ""))
	var bonus_text: String = "\n".join(bonus_lines)

	_hover_tip_icon.texture = icon
	_hover_tip_desc.text = "%s\n%s\n%s" % [name_text, bonus_text, desc_text]
	_hover_tip_hint.text = action_text

	_relayout_hover_tip()

func _relayout_hover_tip() -> void:
	if _hover_tip_root == null:
		return
	_hover_tip_root.reset_size()
	var min_size: Vector2 = _hover_tip_root.get_combined_minimum_size()
	_hover_tip_root.size = Vector2(220, min_size.y)

func _is_item_equipped(item_id: String) -> bool:
	if _game_state == null:
		return false
	var eq: Dictionary = _game_state.get("equipped")
	return (
		str(eq.get("weapon", "")) == item_id
		or str(eq.get("armor", "")) == item_id
		or str(eq.get("ring", "")) == item_id
	)

func _connect_equip_slot_hover() -> void:
	if weapon_slot:
		weapon_slot.mouse_entered.connect(_on_equip_slot_entered.bind("weapon"))
		weapon_slot.mouse_exited.connect(_on_equip_slot_exited.bind("weapon"))
	if armor_slot:
		armor_slot.mouse_entered.connect(_on_equip_slot_entered.bind("armor"))
		armor_slot.mouse_exited.connect(_on_equip_slot_exited.bind("armor"))
	if ring_slot:
		ring_slot.mouse_entered.connect(_on_equip_slot_entered.bind("ring"))
		ring_slot.mouse_exited.connect(_on_equip_slot_exited.bind("ring"))
		
func _on_equip_slot_entered(slot: String) -> void:
	if _game_state == null:
		return
	var eq: Dictionary = _game_state.get("equipped")
	var item_id: String = str(eq.get(slot, ""))
	if item_id.is_empty():
		return

	_hover_source = "equip"
	_hover_slot = slot
	_hover_item_id = item_id
	_update_hover_tip_content(_hover_item_id, "按F脱下")

func _on_equip_slot_exited(_slot: String) -> void:
	_hover_source = ""
	_hover_slot = ""
	_hover_item_id = ""
	if _hover_tip_root:
		_hover_tip_root.visible = false
		
func _try_unequip_hover_item() -> void:
	if _game_state == null:
		return
	if _hover_slot.is_empty():
		return
	if not _game_state.has_method("unequip_slot"):
		return

	_game_state.call("unequip_slot", _hover_slot)
	_refresh_all()

func _on_equipment_changed(_slot: String, _item_id: String) -> void:
	_refresh_all()

func _on_forge_changed(_item_id: String, _level: int) -> void:
	_refresh_all()

	# 如果此时正悬停某个装备，立即刷新浮窗文本
	if _opened and not _hover_item_id.is_empty():
		var action_text := "按F穿戴"
		if _hover_source == "equip":
			action_text = "按F脱下"
		_update_hover_tip_content(_hover_item_id, action_text)

func _get_forge_level(item_id: String) -> int:
	if _game_state and _game_state.has_method("get_forge_level"):
		return int(_game_state.call("get_forge_level", item_id))
	return 0

func _format_item_name_with_level(item_id: String, cfg: Dictionary) -> String:
	var lv: int = _get_forge_level(item_id)
	var base_name: String = str(cfg.get("name", item_id))
	return "%s(+%d)" % [base_name, lv]
