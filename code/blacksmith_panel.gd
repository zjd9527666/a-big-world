extends Control
class_name BlacksmithPanel

signal forge_requested
signal buy_requested(item_id: String)
signal panel_closed

@export var title_path: NodePath = NodePath("Root/Title")
@export var gold_path: NodePath = NodePath("Root/Gold")
@export var list_path: NodePath = NodePath("Root/List")
@export var desc_path: NodePath = NodePath("Root/Desc")
@export var tip_path: NodePath = NodePath("Root/Tip")
@export var feedback_path: NodePath = NodePath("Root/Feedback")

const MODE_MENU: int = 0
const MODE_SHOP: int = 1

@onready var _title: Label = get_node(title_path)
@onready var _gold: Label = get_node(gold_path)
@onready var _list: ItemList = get_node(list_path)
@onready var _desc: Label = get_node(desc_path)
@onready var _tip: Label = get_node(tip_path)
@onready var _feedback: Label = get_node(feedback_path)

var _mode: int = MODE_MENU
var _options: PackedStringArray = []
var _shop_items: Array[Dictionary] = []
var _npc_name: String = ""

func _ready() -> void:
	visible = false
	_feedback.text = ""

func open_panel(npc_name: String, options: PackedStringArray, shop_items: Array[Dictionary], gold: int) -> void:
	_npc_name = npc_name
	_options = options
	_shop_items = shop_items
	_mode = MODE_MENU

	_title.text = "%s 交互" % _npc_name
	set_gold(gold)
	_feedback.text = ""
	_tip.text = "[F/回车确认] [ESC返回/关闭]"
	_rebuild_list()
	visible = true

func hide_panel() -> void:
	visible = false

func set_gold(value: int) -> void:
	_gold.text = "金币：%d" % value

func show_feedback(text: String, success: bool) -> void:
	_feedback.text = text
	_feedback.modulate = Color(0.25, 0.55, 0.25, 1.0) if success else Color(0.75, 0.2, 0.2, 1.0)

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return

	# 鼠标滚轮切换当前选中项
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_move_selection(-1)
			get_viewport().set_input_as_handled()
			return
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_move_selection(1)
			get_viewport().set_input_as_handled()
			return

	if event.is_action_pressed("ui_cancel"):
		if _mode == MODE_SHOP:
			_mode = MODE_MENU
			_feedback.text = ""
			_rebuild_list()
		else:
			hide_panel()
			panel_closed.emit()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed("interact") or event.is_action_pressed("ui_accept"):
		_confirm_selection()
		get_viewport().set_input_as_handled()

func _move_selection(step: int) -> void:
	if _list.item_count <= 0:
		return

	var selected: PackedInt32Array = _list.get_selected_items()
	var current: int = 0
	if not selected.is_empty():
		current = int(selected[0])

	var next_index: int = wrapi(current + step, 0, _list.item_count)
	_list.deselect_all()
	_list.select(next_index)
	_list.ensure_current_is_visible()

func _confirm_selection() -> void:
	var selected: PackedInt32Array = _list.get_selected_items()
	if selected.is_empty():
		return

	var index: int = int(selected[0])

	if _mode == MODE_MENU:
		if index == 0:
			_mode = MODE_SHOP
			_feedback.text = ""
			_rebuild_list()
		else:
			forge_requested.emit()
		return

	if index < 0 or index >= _shop_items.size():
		return

	var item: Dictionary = _shop_items[index]
	var item_id: String = str(item.get("id", ""))
	if item_id.is_empty():
		return

	buy_requested.emit(item_id)

func _rebuild_list() -> void:
	_list.clear()

	if _mode == MODE_MENU:
		_title.text = "%s - 选择服务" % _npc_name
		_desc.text = "铁匠服务：先实现商店，锻造后续接入。"
		for name_text in _options:
			_list.add_item(name_text)
	else:
		_title.text = "%s - 商店" % _npc_name
		_desc.text = "选择装备后按 [F/回车] 购买。"
		for cfg in _shop_items:
			var line := "%s  -  %d G" % [str(cfg.get("name", "未知装备")), int(cfg.get("price", 0))]
			_list.add_item(line)

	if _list.item_count > 0:
		_list.select(0)
