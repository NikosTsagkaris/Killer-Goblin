@tool
extends Node3D
class_name WorldZone

## Modular world region that streams/culls its visuals, detail props,
## OmniLight3Ds, and GPUParticles3D based on distance from the player/camera.

@export var zone_center: Vector3 = Vector3.ZERO
@export var structure_radius: float = 115.0
@export var detail_radius: float = 65.0
@export var scene_path: String = ""

var visual_root: Node3D
var detail_root: Node3D

var _lights: Array[OmniLight3D] = []
var _particles: Array[GPUParticles3D] = []
var _structures_active: bool = true
var _details_active: bool = true
var _load_state: int = 0 # 0 = inline/loaded, 1 = pending, 2 = loading_threaded


func _init(p_name: String = "WorldZone", p_center: Vector3 = Vector3.ZERO, p_struct_r: float = 115.0, p_detail_r: float = 65.0) -> void:
	name = p_name
	zone_center = p_center
	structure_radius = p_struct_r
	detail_radius = p_detail_r

	visual_root = Node3D.new()
	visual_root.name = "Structures"
	add_child(visual_root)

	detail_root = Node3D.new()
	detail_root.name = "Details"
	add_child(detail_root)


# Cache lights/particles and apply detail visibility culling distances
func finalize_zone() -> void:
	_lights.clear()
	_particles.clear()
	_collect_fx_and_optimize(visual_root, false)
	_collect_fx_and_optimize(detail_root, true)


func _collect_fx_and_optimize(node: Node, is_detail: bool) -> void:
	if node is OmniLight3D:
		var l := node as OmniLight3D
		l.shadow_enabled = false
		l.distance_fade_enabled = true
		l.distance_fade_begin = 28.0
		l.distance_fade_length = 12.0
		_lights.append(l)
	elif node is GPUParticles3D:
		_particles.append(node as GPUParticles3D)
	elif is_detail and node is GeometryInstance3D:
		var gi := node as GeometryInstance3D
		if gi.visibility_range_end <= 0.0:
			gi.visibility_range_end = detail_radius
			gi.visibility_range_end_margin = 8.0

	for c: Node in node.get_children():
		_collect_fx_and_optimize(c, is_detail)


# Stream zone in when near, toggle structure/detail LODs, and unload far zones to save RAM
func update_lod(focus_pos: Vector3, allow_load: bool = true) -> bool:
	var dx := focus_pos.x - zone_center.x
	var dz := focus_pos.z - zone_center.z
	var dist_sq := dx * dx + dz * dz
	var loaded_now := false

	var unload_r := structure_radius + 45.0
	if _load_state == 0 and scene_path != "" and dist_sq > unload_r * unload_r:
		_unload_zone()
		return false

	var want_struct := dist_sq <= structure_radius * structure_radius
	if _load_state == 1 and want_struct and scene_path != "" and allow_load:
		var packed := ResourceLoader.load(scene_path) as PackedScene
		if packed:
			var inst := packed.instantiate()
			add_child(inst)
			_rebind_roots(inst)
			finalize_zone()
		_load_state = 0
		loaded_now = true

	if want_struct != _structures_active:
		_structures_active = want_struct
		if visual_root:
			visual_root.visible = want_struct

	var want_detail := dist_sq <= detail_radius * detail_radius
	if want_detail != _details_active:
		_details_active = want_detail
		if detail_root:
			detail_root.visible = want_detail
		for l: OmniLight3D in _lights:
			if is_instance_valid(l):
				l.visible = want_detail
		for gp: GPUParticles3D in _particles:
			if is_instance_valid(gp):
				gp.emitting = want_detail
				gp.visible = want_detail
	return loaded_now


func mark_deferred_scene(p_scene_path: String) -> void:
	scene_path = p_scene_path
	_load_state = 1


# Free loaded structure/detail children when player leaves unload_r to reclaim RAM
func _unload_zone() -> void:
	_lights.clear()
	_particles.clear()
	if visual_root:
		for c: Node in visual_root.get_children():
			c.queue_free()
	if detail_root:
		for c: Node in detail_root.get_children():
			c.queue_free()
	_structures_active = false
	_details_active = false
	_load_state = 1


func ensure_loaded_sync() -> void:
	if _load_state == 0 or scene_path == "":
		return
	var packed: PackedScene = null
	if _load_state == 2:
		var status := ResourceLoader.load_threaded_get_status(scene_path)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			packed = ResourceLoader.load_threaded_get(scene_path) as PackedScene
	if not packed:
		packed = load(scene_path) as PackedScene
	if packed:
		var inst := packed.instantiate()
		add_child(inst)
		_rebind_roots(inst)
		finalize_zone()
	_load_state = 0


func _rebind_roots(inst: Node) -> void:
	var s := inst.get_node_or_null("Structures") as Node3D
	var d := inst.get_node_or_null("Details") as Node3D
	if s:
		if visual_root and visual_root.get_parent() == self:
			visual_root.queue_free()
		visual_root = s
	if d:
		if detail_root and detail_root.get_parent() == self:
			detail_root.queue_free()
		detail_root = d


func bake_to_scene(dir_path: String) -> Error:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))
	var container := Node3D.new()
	container.name = name + "Content"
	var vr := visual_root.duplicate()
	var dr := detail_root.duplicate()
	container.add_child(vr)
	container.add_child(dr)
	_set_owner_recursive(container, container)
	var packed := PackedScene.new()
	var err := packed.pack(container)
	container.free()
	if err != OK:
		return err
	var out_path := dir_path.path_join(name + ".scn")
	return ResourceSaver.save(packed, out_path)


func _set_owner_recursive(node: Node, root_owner: Node) -> void:
	if node != root_owner:
		node.owner = root_owner
	for c: Node in node.get_children():
		_set_owner_recursive(c, root_owner)
