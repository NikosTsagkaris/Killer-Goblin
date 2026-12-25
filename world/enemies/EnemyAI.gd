extends CharacterBody3D
class_name EnemyAI

## NavMesh-driven enemy with Area3D aggro detection, patrol, chase,
## telegraphed melee attack, hit flash, and optional custom .glb/.tscn model.

signal died(enemy: Node3D, gold_reward: int)

enum State { PATROL, CHASE, ATTACK, DEAD }

@export var enemy_name: String = "Raider"
@export var custom_model_scene: PackedScene
@export var max_hp: float = 85.0
@export var move_speed: float = 3.0
@export var chase_speed: float = 4.6
@export var aggro_radius: float = 14.0
@export var attack_range: float = 2.3
@export var attack_damage: float = 14.0
@export var attack_cooldown: float = 1.5
@export var patrol_radius: float = 6.0
@export var gold_reward: int = 20

var hp: float = 85.0
var _state: State = State.PATROL
var _spawn_pos: Vector3
var _patrol_target: Vector3
var _patrol_wait: float = 0.0
var _attack_timer: float = 0.0
var _telegraph_timer: float = 0.0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity") * 2.4

var _player: Node3D = null
var _visual: Node3D
var _nav_agent: NavigationAgent3D
var _aggro_area: Area3D
var _telegraph_ring: MeshInstance3D
var _hp_fill: MeshInstance3D
var _hp_bar_root: Node3D
var _sword_pivot: Node3D


func _ready() -> void:
	add_to_group("enemies")
	collision_layer = 4
	collision_mask = 1
	hp = max_hp
	_spawn_pos = global_position

	_setup_collision_and_nav()
	_setup_aggro_area()
	_build_visual()
	_build_hp_bar()
	_build_telegraph_ring()
	_pick_patrol_point()


func _setup_collision_and_nav() -> void:
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new(); cap.radius = 0.45; cap.height = 1.9
	cs.shape = cap; cs.position = Vector3(0, 0.95, 0)
	add_child(cs)

	_nav_agent = NavigationAgent3D.new()
	_nav_agent.path_desired_distance = 0.6
	_nav_agent.target_desired_distance = 0.8
	add_child(_nav_agent)


func _setup_aggro_area() -> void:
	_aggro_area = Area3D.new()
	_aggro_area.collision_layer = 0
	_aggro_area.collision_mask = 2
	var cs := CollisionShape3D.new()
	var sph := SphereShape3D.new(); sph.radius = aggro_radius
	cs.shape = sph
	_aggro_area.add_child(cs)
	add_child(_aggro_area)
	_aggro_area.body_entered.connect(_on_aggro_entered)


func _on_aggro_entered(body: Node3D) -> void:
	if body.is_in_group("player"):
		_player = body


func _build_visual() -> void:
	_visual = Node3D.new()
	add_child(_visual)

	if custom_model_scene:
		var inst := custom_model_scene.instantiate() as Node3D
		_visual.add_child(inst)
		return

	var armor := StandardMaterial3D.new()
	armor.albedo_color = Color(0.18, 0.19, 0.22); armor.metallic = 0.8; armor.roughness = 0.42
	var eye_mat := StandardMaterial3D.new()
	eye_mat.albedo_color = Color(1.0, 0.2, 0.12); eye_mat.emission_enabled = true
	eye_mat.emission = Color(1.0, 0.18, 0.08); eye_mat.emission_energy_multiplier = 4.0
	var blade_mat := StandardMaterial3D.new()
	blade_mat.albedo_color = Color(0.68, 0.70, 0.75); blade_mat.metallic = 0.92; blade_mat.roughness = 0.24

	_add_mesh(_visual, BoxMesh.new(), Vector3(0.65, 0.85, 0.38), Vector3(0, 1.05, 0), armor)
	_add_mesh(_visual, SphereMesh.new(), Vector3(0.46, 0.46, 0.46), Vector3(0, 1.72, 0), armor)
	_add_mesh(_visual, SphereMesh.new(), Vector3(0.08, 0.08, 0.08), Vector3(-0.09, 1.74, 0.21), eye_mat)
	_add_mesh(_visual, SphereMesh.new(), Vector3(0.08, 0.08, 0.08), Vector3(0.09, 1.74, 0.21), eye_mat)

	_sword_pivot = Node3D.new(); _sword_pivot.position = Vector3(0.44, 1.25, 0.1); _visual.add_child(_sword_pivot)
	_add_mesh(_sword_pivot, BoxMesh.new(), Vector3(0.08, 1.15, 0.14), Vector3(0, 0.48, 0.12), blade_mat)


func _add_mesh(p: Node3D, m: Mesh, sz: Vector3, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	if m is BoxMesh:
		(m as BoxMesh).size = sz
	elif m is SphereMesh:
		(m as SphereMesh).radius = sz.x * 0.5; (m as SphereMesh).height = sz.y
	mi.mesh = m; mi.position = pos; mi.material_override = mat
	p.add_child(mi)


func _build_hp_bar() -> void:
	_hp_bar_root = Node3D.new(); _hp_bar_root.position = Vector3(0, 2.35, 0); add_child(_hp_bar_root)
	var bg_m := QuadMesh.new(); bg_m.size = Vector2(1.15, 0.14)
	var bg_mat := StandardMaterial3D.new(); bg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bg_mat.albedo_color = Color(0.06, 0.06, 0.06, 0.85); bg_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	bg_m.material = bg_mat
	var bg := MeshInstance3D.new(); bg.mesh = bg_m; _hp_bar_root.add_child(bg)

	var fill_m := QuadMesh.new(); fill_m.size = Vector2(1.1, 0.09)
	var f_mat := StandardMaterial3D.new(); f_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	f_mat.albedo_color = Color(0.86, 0.16, 0.14); f_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fill_m.material = f_mat
	_hp_fill = MeshInstance3D.new(); _hp_fill.mesh = fill_m; _hp_fill.position.z = 0.01
	_hp_bar_root.add_child(_hp_fill)


func _build_telegraph_ring() -> void:
	_telegraph_ring = MeshInstance3D.new()
	var t := TorusMesh.new(); t.inner_radius = 0.65; t.outer_radius = 0.88
	var mat := StandardMaterial3D.new(); mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.22, 0.10, 0.85); mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	t.material = mat; _telegraph_ring.mesh = t; _telegraph_ring.position.y = 0.12; _telegraph_ring.visible = false
	add_child(_telegraph_ring)


func _physics_process(delta: float) -> void:
	if _state == State.DEAD:
		return
	if not is_on_floor():
		velocity.y -= _gravity * delta

	if _player == null:
		var ps := get_tree().get_nodes_in_group("player")
		if ps.size() > 0 and (ps[0] as Node3D).global_position.distance_to(global_position) <= aggro_radius:
			_player = ps[0] as Node3D

	_attack_timer = maxf(0.0, _attack_timer - delta)
	if _telegraph_timer > 0.0:
		_telegraph_timer -= delta
		if _telegraph_timer <= 0.0:
			_telegraph_ring.visible = false
			_execute_attack()

	var dist := INF
	if is_instance_valid(_player) and (not _player.has_method("is_alive") or _player.is_alive()):
		dist = global_position.distance_to(_player.global_position)
	else:
		_player = null

	if _player == null or dist > aggro_radius * 1.5:
		_state = State.PATROL
	elif dist <= attack_range:
		_state = State.ATTACK
	else:
		_state = State.CHASE

	match _state:
		State.PATROL: _do_patrol(delta)
		State.CHASE: _do_chase(delta)
		State.ATTACK: _do_attack(delta)

	move_and_slide()
	_animate_sword(delta)


func _do_patrol(delta: float) -> void:
	var to_t := _patrol_target - global_position; to_t.y = 0.0
	if to_t.length() < 0.7:
		velocity.x = move_toward(velocity.x, 0.0, 10.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 10.0 * delta)
		_patrol_wait -= delta
		if _patrol_wait <= 0.0:
			_pick_patrol_point()
	else:
		var d := to_t.normalized()
		velocity.x = d.x * (move_speed * 0.65); velocity.z = d.z * (move_speed * 0.65)
		_face_dir(d, delta)


func _do_chase(delta: float) -> void:
	_nav_agent.target_position = _player.global_position
	var nxt := _nav_agent.get_next_path_position()
	var to_n := nxt - global_position; to_n.y = 0.0
	if to_n.length_squared() < 0.05:
		to_n = _player.global_position - global_position; to_n.y = 0.0
	var d := to_n.normalized()
	velocity.x = d.x * chase_speed; velocity.z = d.z * chase_speed
	_face_dir(d, delta)


func _do_attack(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 14.0 * delta)
	velocity.z = move_toward(velocity.z, 0.0, 14.0 * delta)
	var to_p := _player.global_position - global_position; to_p.y = 0.0
	if to_p.length_squared() > 0.01:
		_face_dir(to_p.normalized(), delta)
	if _attack_timer <= 0.0 and _telegraph_timer <= 0.0:
		_attack_timer = attack_cooldown
		_telegraph_timer = 0.38
		_telegraph_ring.visible = true


func _execute_attack() -> void:
	if _state == State.DEAD or not is_instance_valid(_player):
		return
	if global_position.distance_to(_player.global_position) <= attack_range + 0.6:
		if _player.has_method("take_damage"):
			_player.take_damage(attack_damage, global_position)


func _animate_sword(delta: float) -> void:
	if not _sword_pivot:
		return
	if _telegraph_timer > 0.0:
		_sword_pivot.rotation.x = lerp(_sword_pivot.rotation.x, -0.9, 14.0 * delta)
	elif _attack_timer > attack_cooldown - 0.3:
		_sword_pivot.rotation.x = lerp(_sword_pivot.rotation.x, 1.5, 20.0 * delta)
	else:
		_sword_pivot.rotation.x = lerp(_sword_pivot.rotation.x, 0.0, 10.0 * delta)


func _face_dir(dir: Vector3, delta: float) -> void:
	_visual.rotation.y = lerp_angle(_visual.rotation.y, atan2(dir.x, dir.z), 10.0 * delta)


func take_damage(amount: float, from_pos: Vector3, _is_crit: bool = false) -> void:
	if _state == State.DEAD:
		return
	hp = maxf(0.0, hp - amount)
	_update_hp_bar()
	var kb := global_position - from_pos; kb.y = 0.0
	if kb.length_squared() > 0.001:
		kb = kb.normalized() * 4.5
		velocity.x += kb.x; velocity.z += kb.z
	if hp <= 0.0:
		_die()


func _die() -> void:
	_state = State.DEAD
	_hp_bar_root.visible = false
	emit_signal("died", self, gold_reward)
	var tw := create_tween()
	tw.tween_property(_visual, "rotation:x", deg_to_rad(-88.0), 0.35)
	tw.tween_interval(1.4)
	tw.tween_callback(queue_free)


func _update_hp_bar() -> void:
	var r := clampf(hp / max_hp, 0.0, 1.0)
	_hp_fill.scale.x = maxf(0.001, r)
	_hp_fill.position.x = -(1.0 - r) * 0.55


func _pick_patrol_point() -> void:
	var a := randf() * TAU
	var d := randf_range(1.5, patrol_radius)
	_patrol_target = _spawn_pos + Vector3(cos(a) * d, 0.0, sin(a) * d)
	_patrol_wait = randf_range(1.0, 2.5)
