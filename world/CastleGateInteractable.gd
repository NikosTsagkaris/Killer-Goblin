extends Node3D
class_name CastleGateInteractable

## Interactive F16 Castle / Dungeon Gate that starts closed and opens smoothly with [E].

@export var gate_title: String = "Castle Gate"
@export var requires_key: bool = false

var opened: bool = false
var _portcullis: Node3D
var _leaf_l: Node3D
var _leaf_r: Node3D
var _blocker_col: CollisionShape3D


func _ready() -> void:
	add_to_group("interactables")
	_build_gate()
	var players := get_tree().get_nodes_in_group("player")
	if players.size() > 0:
		var og: Variant = players[0].get_meta("opened_gates", [])
		if og is Array and (og as Array).has(gate_title):
			opened = true
			if _blocker_col:
				_blocker_col.set_deferred("disabled", true)
			if _portcullis:
				_portcullis.position.y = 4.1
			if _leaf_l:
				_leaf_l.rotation.y = deg_to_rad(-82.0)
			if _leaf_r:
				_leaf_r.rotation.y = deg_to_rad(82.0)


# Build portcullis, oak gate leaves, and physical blocker collider
func _build_gate() -> void:
	var port_p := "res://assets/models/f16/glb/SM_F16_Portcullis_Oak_Iron.glb"
	if ResourceLoader.exists(port_p):
		_portcullis = (load(port_p) as PackedScene).instantiate() as Node3D
		_portcullis.position = Vector3(0, 0.0, 0.2)
		add_child(_portcullis)

	var left_p := "res://assets/models/f16/glb/SM_F16_Gate_Leaf_Oak_Left.glb"
	if ResourceLoader.exists(left_p):
		_leaf_l = Node3D.new()
		_leaf_l.position = Vector3(-1.72, 0.0, -0.35)
		add_child(_leaf_l)
		var li := (load(left_p) as PackedScene).instantiate() as Node3D
		_leaf_l.add_child(li)

	var right_p := "res://assets/models/f16/glb/SM_F16_Gate_Leaf_Oak_Right.glb"
	if ResourceLoader.exists(right_p):
		_leaf_r = Node3D.new()
		_leaf_r.position = Vector3(1.72, 0.0, -0.35)
		add_child(_leaf_r)
		var ri := (load(right_p) as PackedScene).instantiate() as Node3D
		_leaf_r.add_child(ri)

	var sb := StaticBody3D.new()
	_blocker_col = CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3.9, 5.5, 1.0)
	_blocker_col.shape = box
	_blocker_col.position = Vector3(0, 2.75, 0)
	sb.add_child(_blocker_col)
	add_child(sb)


# Show lock status if requires_key is set and player lacks Sanctum Key
func get_prompt(player: Node) -> String:
	if opened:
		return ""
	if requires_key and player and not bool(player.get_meta("has_sanctum_key", false)):
		return "[LOCKED] %s — Requires Sanctum Key" % gate_title
	return "[E] Unlock %s" % gate_title if requires_key else "[E] Open %s" % gate_title


# Unlock/open gate, disable blocker collider, and animate portcullis + doors
func interact(player: Node) -> void:
	if opened:
		return
	if requires_key and player and not bool(player.get_meta("has_sanctum_key", false)):
		var hud := player.get_parent().get_node_or_null("HUD") if player.get_parent() else null
		if hud and hud.has_method("show_dialogue"):
			hud.show_dialogue(gate_title, "Locked! Find the Sanctum Key hidden deep inside the Castle Mazes.")
		return
	opened = true
	if player:
		var og: Array = (player.get_meta("opened_gates", []) as Array).duplicate()
		if not og.has(gate_title):
			og.append(gate_title)
			player.set_meta("opened_gates", og)
	if _blocker_col:
		_blocker_col.set_deferred("disabled", true)
	if player and player.get("sfx"):
		player.get("sfx").play("door", 0.04, -1.0)

	var tw := create_tween().set_parallel(true)
	if _portcullis:
		tw.tween_property(_portcullis, "position:y", 4.1, 0.9).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if _leaf_l:
		tw.tween_property(_leaf_l, "rotation:y", deg_to_rad(-82.0), 0.95).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if _leaf_r:
		tw.tween_property(_leaf_r, "rotation:y", deg_to_rad(82.0), 0.95).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
