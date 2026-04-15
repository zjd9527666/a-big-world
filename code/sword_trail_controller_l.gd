extends Node

@export var animation_player_path: NodePath = NodePath("../AnimationPlayer")
@export var tip_marker_path: NodePath = NodePath("../Rig/Skeleton3D/handslot_l/Knife_Offhand/TipMarker")
@export var trail_mesh_path: NodePath = NodePath("../SwordTrail_L")

@export var attack_animations: Array[StringName] = [
	&"1H_Melee_Attack_Chop",
	&"1H_Melee_Attack_Slice_Diagonal",
	&"1H_Melee_Attack_Slice_Horizontal",
	&"1H_Melee_Attack_Stab",
	&"2H_Melee_Attack_Stab"
]

@export_range(0.005, 0.3, 0.005) var trail_width: float = 0.09
@export_range(0.02, 0.5, 0.01) var sample_interval: float = 0.03
@export_range(0.0, 0.2, 0.001) var min_sample_distance: float = 0.015
@export_range(0.05, 2.0, 0.01) var trail_lifetime: float = 0.22
@export_range(4, 128, 1) var max_points: int = 28

var _anim_player: AnimationPlayer
var _tip_marker: Node3D
var _trail_mesh_instance: MeshInstance3D
var _mesh: ImmediateMesh

var _points: Array[Vector3] = []
var _times: Array[float] = []

var _clock: float = 0.0
var _sample_accum: float = 0.0
var _is_attacking: bool = false
var _is_fading: bool = false

func _ready() -> void:
	_anim_player = get_node_or_null(animation_player_path)
	_tip_marker = get_node_or_null(tip_marker_path)
	_trail_mesh_instance = get_node_or_null(trail_mesh_path)

	if _anim_player == null:
		push_error("SwordTrail: AnimationPlayer path invalid: %s" % animation_player_path)
		return
	if _tip_marker == null:
		push_error("SwordTrail: TipMarker path invalid: %s" % tip_marker_path)
		return
	if _trail_mesh_instance == null:
		push_error("SwordTrail: SwordTrail path invalid: %s" % trail_mesh_path)
		return

	_mesh = ImmediateMesh.new()
	_trail_mesh_instance.mesh = _mesh
	_trail_mesh_instance.visible = false
	_trail_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_anim_player.animation_started.connect(_on_animation_started)
	_anim_player.animation_finished.connect(_on_animation_finished)

func _process(delta: float) -> void:
	if _mesh == null:
		return

	_clock += delta

	if _is_attacking:
		_sample_accum += delta
		if _sample_accum >= sample_interval:
			_sample_accum = 0.0
			_add_sample_point(false)

	_prune_old_points()
	_rebuild_mesh()

	if _is_fading and _points.is_empty():
		_is_fading = false
		_trail_mesh_instance.visible = false

func _on_animation_started(anim_name: StringName) -> void:
	if anim_name in attack_animations:
		_start_trail()

func _on_animation_finished(anim_name: StringName) -> void:
	if anim_name in attack_animations:
		# 连招时 finished/start 可能同帧邻接，延后一帧判断更稳
		call_deferred("_deferred_stop_check")

func _deferred_stop_check() -> void:
	if not _is_current_attack_anim():
		_stop_trail()

func _is_current_attack_anim() -> bool:
	if _anim_player == null:
		return false
	if not _anim_player.is_playing():
		return false
	return StringName(_anim_player.current_animation) in attack_animations

func _start_trail() -> void:
	_is_attacking = true
	_is_fading = false
	_sample_accum = 0.0
	_points.clear()
	_times.clear()
	_trail_mesh_instance.visible = true
	_add_sample_point(true)

func _stop_trail() -> void:
	_is_attacking = false
	_is_fading = true

func _add_sample_point(force: bool) -> void:
	var p: Vector3 = _tip_marker.global_position
	if not force and not _points.is_empty():
		if _points[-1].distance_to(p) < min_sample_distance:
			return

	_points.append(p)
	_times.append(_clock)

	while _points.size() > max_points:
		_points.pop_front()
		_times.pop_front()

func _prune_old_points() -> void:
	while not _times.is_empty() and (_clock - _times[0] > trail_lifetime):
		_points.pop_front()
		_times.pop_front()

func _rebuild_mesh() -> void:
	_mesh.clear_surfaces()

	if _points.size() < 2:
		return

	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return

	var seg_count := _points.size() - 1
	var built_any := false

	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)

	for i in seg_count:
		var p0: Vector3 = _points[i]
		var p1: Vector3 = _points[i + 1]

		var age0: float = clampf((_clock - _times[i]) / trail_lifetime, 0.0, 1.0)
		var age1: float = clampf((_clock - _times[i + 1]) / trail_lifetime, 0.0, 1.0)

		var alpha0: float = 1.0 - age0
		var alpha1: float = 1.0 - age1
		if alpha0 <= 0.001 and alpha1 <= 0.001:
			continue

		var tangent := (p1 - p0).normalized()
		if tangent == Vector3.ZERO:
			continue

		var mid := (p0 + p1) * 0.5
		var to_cam := (cam.global_position - mid).normalized()

		var side := tangent.cross(to_cam).normalized()
		if side.length_squared() < 0.00001:
			side = tangent.cross(Vector3.UP).normalized()
		if side.length_squared() < 0.00001:
			continue

		var w0 := trail_width * alpha0
		var w1 := trail_width * alpha1

		var v0l := p0 + side * (w0 * 0.5)
		var v0r := p0 - side * (w0 * 0.5)
		var v1l := p1 + side * (w1 * 0.5)
		var v1r := p1 - side * (w1 * 0.5)

		var lv0l := _trail_mesh_instance.to_local(v0l)
		var lv0r := _trail_mesh_instance.to_local(v0r)
		var lv1l := _trail_mesh_instance.to_local(v1l)
		var lv1r := _trail_mesh_instance.to_local(v1r)

		var u0 := float(i) / float(seg_count)
		var u1 := float(i + 1) / float(seg_count)

		_add_vtx(lv0l, Color(1, 1, 1, alpha0), Vector2(u0, 0.0))
		_add_vtx(lv1l, Color(1, 1, 1, alpha1), Vector2(u1, 0.0))
		_add_vtx(lv1r, Color(1, 1, 1, alpha1), Vector2(u1, 1.0))

		_add_vtx(lv0l, Color(1, 1, 1, alpha0), Vector2(u0, 0.0))
		_add_vtx(lv1r, Color(1, 1, 1, alpha1), Vector2(u1, 1.0))
		_add_vtx(lv0r, Color(1, 1, 1, alpha0), Vector2(u0, 1.0))

		built_any = true

	_mesh.surface_end()

	if not built_any:
		_mesh.clear_surfaces()

func _add_vtx(pos: Vector3, col: Color, uv: Vector2) -> void:
	_mesh.surface_set_color(col)
	_mesh.surface_set_uv(uv)
	_mesh.surface_add_vertex(pos)
