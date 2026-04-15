extends Control
class_name ForgePanel

signal panel_closed

@export var selected_slot_path: NodePath = NodePath("Root/HSplitContainer/Left/SelectedWeaponSlot")
@export var current_level_path: NodePath = NodePath("Root/HSplitContainer/Left/InfoRow/CurrentLevelLabel")
@export var cost_path: NodePath = NodePath("Root/HSplitContainer/Left/InfoRow/CostLabel")
@export var rate_path: NodePath = NodePath("Root/HSplitContainer/Left/InfoRow/RateLabel")
@export var gold_path: NodePath = NodePath("Root/HSplitContainer/Left/InfoRow/GoldLabel")
@export var forge_button_path: NodePath = NodePath("Root/HSplitContainer/Left/ForgeButton")
@export var leave_button_path: NodePath = NodePath("Root/HSplitContainer/Left/LeaveButton")
@export var weapon_list_path: NodePath = NodePath("Root/HSplitContainer/Right/WeaponList")

@onready var _selected_slot: PanelContainer = get_node(selected_slot_path)
@onready var _current_level: Label = get_node(current_level_path)
@onready var _cost: Label = get_node(cost_path)
@onready var _rate: Label = get_node(rate_path)
@onready var _gold: Label = get_node_or_null(gold_path)
@onready var _forge_btn: Button = get_node(forge_button_path)
@onready var _leave_btn: Button = get_node(leave_button_path)
@onready var _weapon_list: ItemList = get_node(weapon_list_path)
@onready var _split: HSplitContainer = get_node("Root/HSplitContainer")

var _game_state: Node = null
var _target_item_id: String = ""
var _item_ids: PackedStringArray = []
var _hover_item_index: int = -1
var _hover_item_id: String = ""

var _hover_tip_root: PanelContainer
var _hover_tip_icon: TextureRect
var _hover_tip_desc: Label
var _hover_tip_hint: Label

func _ready() -> void:
	visible = false
	_game_state = get_node_or_null("/root/GameState")
	_forge_btn.pressed.connect(_on_forge_pressed)
	_leave_btn.pressed.connect(_on_leave_pressed)
	_weapon_list.mouse_exited.connect(_on_weapon_list_mouse_exited)
	_weapon_list.max_columns = 1
	_weapon_list.same_column_width = true
	_weapon_list.fixed_column_width = 96
	_weapon_list.fixed_icon_size = Vector2i(84, 84)
	_create_hover_tip()
	if _game_state and _game_state.has_signal("gold_changed"):
		_game_state.connect("gold_changed", _on_gold_changed)

func open_panel() -> void:
	visible = true
	_set_mouse_for_forge(true)

	await get_tree().process_frame
	if _split:
		_split.split_offset = int(_split.size.x * 0.7)
	_rebuild_weapon_list()
	_clear_target()
	_hover_item_index = -1
	_hover_item_id = ""
	_hover_tip_root.visible = false
	_refresh_gold_info()

func hide_panel() -> void:
	visible = false
	_set_mouse_for_forge(false)

	_hover_item_index = -1
	_hover_item_id = ""
	if _hover_tip_root:
		_hover_tip_root.visible = false

func _rebuild_weapon_list() -> void:
	_weapon_list.clear()
	_item_ids.clear()

	if _game_state == null or not _game_state.has_method("get_owned_equipment"):
		return

	var equips: PackedStringArray = _game_state.call("get_owned_equipment")
	for item_id in equips:
		var cfg: Dictionary = EquipmentCatalog.get_item(item_id)
		var name_text: String = _format_item_name_with_level(item_id, cfg)
		var icon: Texture2D = EquipmentCatalog.get_icon(item_id)

		# 先添加，再拿索引
		_weapon_list.add_item("", icon)
		var index: int = _weapon_list.item_count - 1
		_weapon_list.set_item_tooltip(index, name_text)

		_item_ids.append(item_id)

	# 默认选第一个
	if _weapon_list.item_count > 0:
		_weapon_list.select(0)

func _process(_delta: float) -> void:
	if not visible:
		return

	_update_hover_from_weapon_list()

	if _hover_tip_root == null:
		return

	if _hover_item_index >= 0 and not _hover_item_id.is_empty():
		_hover_tip_root.visible = true
		var pos := get_local_mouse_position() + Vector2(14, 16)
		var tip_size := _hover_tip_root.size
		var view_size := get_viewport_rect().size
		if pos.x + tip_size.x > view_size.x:
			pos.x = view_size.x - tip_size.x - 8.0
		if pos.y + tip_size.y > view_size.y:
			pos.y = view_size.y - tip_size.y - 8.0
		_hover_tip_root.position = pos
	else:
		_hover_tip_root.visible = false

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return

	if event.is_action_pressed("ui_cancel"):
		_on_leave_pressed()
		return

	# F 放入：优先使用鼠标悬停项，否则使用当前选中项
	if event.is_action_pressed("interact"):
		var idx := _hover_item_index
		if idx < 0:
			var selected: PackedInt32Array = _weapon_list.get_selected_items()
			if selected.is_empty():
				return
			idx = int(selected[0])
		if idx < 0 or idx >= _item_ids.size():
			return
		_set_target_weapon(_item_ids[idx])
		get_viewport().set_input_as_handled()

func _set_target_weapon(item_id: String) -> void:
	_target_item_id = item_id
	var icon: Texture2D = EquipmentCatalog.get_icon(item_id)
	_set_slot_icon(_selected_slot, icon)
	_refresh_target_info()

func _clear_target() -> void:
	_target_item_id = ""
	_set_slot_icon(_selected_slot, null)
	_current_level.text = "当前强化等级：-"
	_cost.text = "所需金币：-"
	_rate.text = "成功概率：-"

func _refresh_target_info() -> void:
	if _target_item_id.is_empty() or _game_state == null:
		_clear_target()
		return

	var lv: int = int(_game_state.call("get_forge_level", _target_item_id))
	var cost_value: int = int(_game_state.call("get_forge_cost", _target_item_id))
	var rate_value: float = float(_game_state.call("get_forge_success_rate", _target_item_id))

	_current_level.text = "当前强化等级：+%d" % lv
	_cost.text = "所需金币：%d" % cost_value
	_rate.text = "成功概率：%d%%" % int(round(rate_value))
	_refresh_gold_info()

func _on_forge_pressed() -> void:
	if _target_item_id.is_empty() or _game_state == null:
		return
	if not _game_state.has_method("try_forge_weapon"):
		return

	_game_state.call("try_forge_weapon", _target_item_id)

	_refresh_target_info()
	_rebuild_weapon_list()
	_refresh_gold_info()

	# 强化后立即刷新当前悬浮项内容，避免停留同一格时不更新
	if _hover_item_index >= 0 and not _hover_item_id.is_empty():
		_update_hover_tip_content(_hover_item_id, "按F放入")

	# 如果你只想“成功才刷新”，改成：
	# if bool(result.get("success", false)) and _hover_item_index >= 0 and not _hover_item_id.is_empty():
	#     _update_hover_tip_content(_hover_item_id, "按F放入")

func _on_leave_pressed() -> void:
	hide_panel()
	panel_closed.emit()

func _set_slot_icon(slot: Control, tex: Texture2D) -> void:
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

func _create_hover_tip() -> void:
	_hover_tip_root = PanelContainer.new()
	_hover_tip_root.visible = false
	_hover_tip_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_tip_root.z_index = 999
	_hover_tip_root.custom_minimum_size = Vector2(220, 0)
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

	var hint_box := PanelContainer.new()
	hint_box.custom_minimum_size = Vector2(0, 34)
	hint_box.add_theme_stylebox_override("panel", root_style.duplicate())
	vbox.add_child(hint_box)

	var hint_center := CenterContainer.new()
	hint_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint_center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hint_box.add_child(hint_center)

	_hover_tip_hint = Label.new()
	_hover_tip_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hover_tip_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hover_tip_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_center.add_child(_hover_tip_hint)

func _update_hover_from_weapon_list() -> void:
	var local_pos := _weapon_list.get_local_mouse_position()
	var rect := Rect2(Vector2.ZERO, _weapon_list.size)
	if not rect.has_point(local_pos):
		_clear_hover_item()
		return

	var idx := _weapon_list.get_item_at_position(local_pos, true)
	if idx < 0 or idx >= _item_ids.size():
		_clear_hover_item()
		return

	if idx == _hover_item_index:
		return

	_hover_item_index = idx
	_hover_item_id = _item_ids[idx]
	_update_hover_tip_content(_hover_item_id, "按F放入")

func _on_weapon_list_mouse_exited() -> void:
	_clear_hover_item()

func _clear_hover_item() -> void:
	_hover_item_index = -1
	_hover_item_id = ""
	if _hover_tip_root:
		_hover_tip_root.visible = false

func _update_hover_tip_content(item_id: String, action_text: String) -> void:
	if item_id.is_empty():
		return

	var cfg: Dictionary = EquipmentCatalog.get_item(item_id)
	var icon: Texture2D = EquipmentCatalog.get_icon(item_id)

	var forge_level: int = _get_forge_level(item_id)
	var name_text: String = _format_item_name_with_level(item_id, cfg)

	# 关键：显示“强化后”的当前属性，而不是基础属性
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

func _get_forge_level(item_id: String) -> int:
	if _game_state and _game_state.has_method("get_forge_level"):
		return int(_game_state.call("get_forge_level", item_id))
	return 0

func _format_item_name_with_level(item_id: String, cfg: Dictionary) -> String:
	var lv: int = _get_forge_level(item_id)
	var base_name: String = str(cfg.get("name", item_id))
	return "%s(+%d)" % [base_name, lv]

func _set_mouse_for_forge(opened: bool) -> void:
	if opened:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		# 与背包一致：离开界面后恢复鼠标捕获
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _on_gold_changed(_new_value: int) -> void:
	_refresh_gold_info()

func _refresh_gold_info() -> void:
	if _gold == null:
		return
	if _game_state == null:
		_gold.text = "当前金币：-"
		return
	_gold.text = "当前金币：%d" % int(_game_state.get("gold"))
