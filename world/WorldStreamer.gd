extends Node
class_name WorldStreamer

## Periodically updates WorldZone LODs/visibility based on the player (or active camera) position.

@export var update_interval: float = 0.25

var _zones: Array[WorldZone] = []
var _timer: float = 0.0
var _player: Node3D = null


func register_zones(zones: Array[WorldZone]) -> void:
	_zones = zones
	_timer = update_interval # force immediate evaluation on next frame


func _process(delta: float) -> void:
	if _zones.is_empty():
		return
	_timer += delta
	if _timer < update_interval:
		return
	_timer = 0.0

	var focus_pos := _get_focus_position()
	var loaded_one := false
	for z: WorldZone in _zones:
		if is_instance_valid(z):
			if z.update_lod(focus_pos, not loaded_one):
				loaded_one = true


func _get_focus_position() -> Vector3:
	if not is_instance_valid(_player):
		var players := get_tree().get_nodes_in_group("player")
		if players.size() > 0:
			_player = players[0] as Node3D
	if is_instance_valid(_player):
		return _player.global_position
	var cam := get_viewport().get_camera_3d()
	if cam:
		return cam.global_position
	return Vector3.ZERO
