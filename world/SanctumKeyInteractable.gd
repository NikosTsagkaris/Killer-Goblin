extends Node3D
class_name SanctumKeyInteractable

## Collectible Sanctum Key hidden in the Castle Maze to unlock the Boss Throne Room Gate.

var kind: String = "relic"
var opened: bool = false
var _collected: bool = false
var _key_visual: Node3D
var _t: float = 0.0


func _ready() -> void:
	var players := get_tree().get_nodes_in_group("player")
	if players.size() > 0 and bool(players[0].get_meta("has_sanctum_key", false)):
		queue_free()
		return
	add_to_group("interactables")
	_build_visual()


# Build stone pedestal, glowing golden key mesh, and beacon light
func _build_visual() -> void:
	var ped_mesh := CylinderMesh.new()
	ped_mesh.top_radius = 0.45
	ped_mesh.bottom_radius = 0.55
	ped_mesh.height = 0.9
	var ped_mat := StandardMaterial3D.new()
	ped_mat.albedo_color = Color(0.24, 0.22, 0.26)
	ped_mat.roughness = 0.85
	ped_mesh.material = ped_mat
	var ped := MeshInstance3D.new()
	ped.mesh = ped_mesh
	ped.position = Vector3(0, 0.45, 0)
	add_child(ped)

	_key_visual = Node3D.new()
	_key_visual.position = Vector3(0, 1.35, 0)
	add_child(_key_visual)

	var gold_mat := StandardMaterial3D.new()
	gold_mat.albedo_color = Color(1.0, 0.82, 0.22)
	gold_mat.metallic = 0.88
	gold_mat.roughness = 0.2
	gold_mat.emission_enabled = true
	gold_mat.emission = Color(1.0, 0.72, 0.15)
	gold_mat.emission_energy_multiplier = 1.6

	var ring := TorusMesh.new()
	ring.inner_radius = 0.14
	ring.outer_radius = 0.24
	ring.material = gold_mat
	var r_mi := MeshInstance3D.new()
	r_mi.mesh = ring
	r_mi.rotation_degrees.x = 90.0
	r_mi.position = Vector3(0, 0.28, 0)
	_key_visual.add_child(r_mi)

	var shaft := BoxMesh.new()
	shaft.size = Vector3(0.08, 0.48, 0.08)
	shaft.material = gold_mat
	var s_mi := MeshInstance3D.new()
	s_mi.mesh = shaft
	s_mi.position = Vector3(0, -0.05, 0)
	_key_visual.add_child(s_mi)

	var tooth := BoxMesh.new()
	tooth.size = Vector3(0.18, 0.12, 0.08)
	tooth.material = gold_mat
	var t_mi := MeshInstance3D.new()
	t_mi.mesh = tooth
	t_mi.position = Vector3(0.08, -0.22, 0)
	_key_visual.add_child(t_mi)

	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.82, 0.25)
	light.light_energy = 2.2
	light.omni_range = 6.5
	light.position = Vector3(0, 1.4, 0)
	add_child(light)


# Rotate and bob the key above its pedestal while uncollected
func _process(delta: float) -> void:
	if _collected or not is_instance_valid(_key_visual):
		return
	_t += delta
	_key_visual.rotation.y += delta * 1.8
	_key_visual.position.y = 1.35 + sin(_t * 2.6) * 0.12


func get_prompt(_player: Node) -> String:
	return "" if _collected else "[E] Take Sanctum Key"


# Grant Sanctum Key metadata to player, notify HUD, and mark as collected
func interact(player: Node) -> void:
	if _collected:
		return
	_collected = true
	opened = true
	if player:
		player.set_meta("has_sanctum_key", true)
		if player.has_signal("stats_changed"):
			player.emit_signal("stats_changed", player.hp, player.max_hp, player.stamina, player.max_stamina, player.gold, true)
		if player.get("sfx"):
			player.get("sfx").play("coin", 0.05, 1.2)
		var hud := player.get_parent().get_node_or_null("HUD") if player.get_parent() else null
		if hud and hud.has_method("show_dialogue"):
			hud.show_dialogue("Sanctum Key", "Sanctum Key acquired! Unlock the Throne Room Gate to face Dread Lord Malakor.")
	queue_free()
