extends Node3D
class_name SpikeTrap

## Timed dungeon floor spike trap with glowing warning telegraph.

@export var cycle_time: float = 3.2
@export var active_duration: float = 1.1
@export var damage: float = 20.0
@export var phase_offset: float = 0.0

var _timer: float = 0.0
var _spikes_node: Node3D
var _warn_mat: StandardMaterial3D
var _hit_cooldown: float = 0.0


func _ready() -> void:
	_timer = phase_offset
	_build_visual()


func _build_visual() -> void:
	var plate_mat := StandardMaterial3D.new()
	plate_mat.albedo_color = Color(0.16, 0.16, 0.18)
	plate_mat.metallic = 0.7
	plate_mat.roughness = 0.5

	_warn_mat = StandardMaterial3D.new()
	_warn_mat.albedo_color = Color(0.35, 0.08, 0.05)
	_warn_mat.emission_enabled = true
	_warn_mat.emission = Color(1.0, 0.22, 0.08)
	_warn_mat.emission_energy_multiplier = 0.0

	var base := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(2.8, 0.08, 2.8)
	bm.material = plate_mat
	base.mesh = bm
	base.position = Vector3(0, 0.04, 0)
	add_child(base)

	var ring := MeshInstance3D.new()
	var rm := BoxMesh.new()
	rm.size = Vector3(2.9, 0.05, 2.9)
	rm.material = _warn_mat
	ring.mesh = rm
	ring.position = Vector3(0, 0.025, 0)
	add_child(ring)

	_spikes_node = Node3D.new()
	_spikes_node.position = Vector3(0, -0.85, 0)
	add_child(_spikes_node)

	var spike_mat := StandardMaterial3D.new()
	spike_mat.albedo_color = Color(0.62, 0.64, 0.68)
	spike_mat.metallic = 0.9
	spike_mat.roughness = 0.25

	for gx: float in [-0.85, 0.0, 0.85]:
		for gz: float in [-0.85, 0.0, 0.85]:
			var sp := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.01; cm.bottom_radius = 0.09; cm.height = 0.95
			cm.material = spike_mat
			sp.mesh = cm
			sp.position = Vector3(gx, 0.45, gz)
			_spikes_node.add_child(sp)


func _physics_process(delta: float) -> void:
	_timer = fmod(_timer + delta, cycle_time)
	_hit_cooldown = maxf(0.0, _hit_cooldown - delta)

	var warn_start := cycle_time - active_duration - 0.75
	var active_start := cycle_time - active_duration

	if _timer >= active_start:
		_warn_mat.emission_energy_multiplier = 3.5
		_spikes_node.position.y = lerp(_spikes_node.position.y, 0.0, 22.0 * delta)
		_check_player_hit()
	elif _timer >= warn_start:
		_warn_mat.emission_energy_multiplier = 2.0 + sin(_timer * 25.0) * 1.2
		_spikes_node.position.y = lerp(_spikes_node.position.y, -0.72, 12.0 * delta)
	else:
		_warn_mat.emission_energy_multiplier = 0.0
		_spikes_node.position.y = lerp(_spikes_node.position.y, -0.92, 10.0 * delta)


func _check_player_hit() -> void:
	if _hit_cooldown > 0.0:
		return
	for p: Node in get_tree().get_nodes_in_group("player"):
		if p is Node3D and p.has_method("take_damage"):
			var d := (p as Node3D).global_position - global_position
			if absf(d.x) < 1.35 and absf(d.z) < 1.35 and absf(d.y) < 1.2:
				_hit_cooldown = 0.85
				p.take_damage(damage, global_position)
