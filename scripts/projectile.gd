extends Area3D
class_name Projectile3D

## 3D projectile used by Castle Archers (enemy) and Goblin Throwing Dagger (player).

var direction: Vector3 = Vector3.FORWARD
var speed: float = 18.0
var damage: float = 15.0
var from_player: bool = false
var lifetime: float = 3.0
var _owner_pos: Vector3 = Vector3.ZERO


func setup(dir: Vector3, spd: float, dmg: float, is_player: bool, owner_p: Vector3) -> void:
	direction = dir.normalized()
	speed = spd
	damage = dmg
	from_player = is_player
	_owner_pos = owner_p


func _ready() -> void:
	collision_layer = 0
	collision_mask = 1 | (4 if from_player else 2)

	var col := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 0.22
	col.shape = sph
	add_child(col)

	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.08, 0.08, 0.55)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.35, 1.0, 0.45) if from_player else Color(1.0, 0.28, 0.15)
	box.material = mat
	mi.mesh = box
	add_child(mi)

	look_at(global_position + direction, Vector3.UP)
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	global_position += direction * speed * delta
	lifetime -= delta
	if lifetime <= 0.0:
		queue_free()


func _on_body_entered(body: Node) -> void:
	if from_player and body.is_in_group("enemies") and body.has_method("take_damage"):
		body.take_damage(damage, _owner_pos, randf() < 0.2)
		var players := get_tree().get_nodes_in_group("player")
		if players.size() > 0:
			players[0].emit_signal("target_hit", body)
		queue_free()
	elif not from_player and body.is_in_group("player") and body.has_method("take_damage"):
		body.take_damage(damage, global_position)
		queue_free()
	elif not body.is_in_group("player") and not body.is_in_group("enemies"):
		queue_free()
