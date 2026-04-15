extends Node3D

@export var npc_name: String = "村民"
@export var talk_distance: float = 3.0
@export var dialogue_lines: PackedStringArray = [
	"近日城外贼寇流窜，请小心行事[按左键跳过]",
]

func _ready() -> void:
	add_to_group("npc")
