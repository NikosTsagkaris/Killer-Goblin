extends CharacterBody3D

signal died(enemy: Node3D, is_boss: bool, is_final_boss: bool, drop_pos: Vector3)

enum State { PATROL, CHASE, ATTACK, DEAD }

@export var enemy_name: String = "Castle Knight"
@export var enemy_style: String = "knight" # "goblin" or "knight"
@export var is_ranged: bool = false
@export var is_boss: bool = false
@export var is_final_boss: bool = false
@export var max_hp: float = 80.0
@export var move_speed: float = 3.2
@export var chase_speed: float = 4.6
@export var detect_range: float = 12.0
@export var attack_range: float = 2.2
@export var attack_damage: float = 14.0
@export var attack_cooldown: float = 1.4
@export var patrol_radius: float = 5.0
@export var gold_reward: int = 15

@onready var visual: Node3D = $Visual
@onready var hp_bar_fill: MeshInstance3D = $HPBar/Fill

var hp: float = 80.0
var _state: State = State.PATROL
var _spawn_pos: Vector3
var _patrol_target: Vector3
var _patrol_wait: float = 0.0
var _attack_timer: float = 0.0
var _attack_anim_time: float = 0.0
var _telegraph_timer: float = 0.0
var _telegraph_ring: MeshInstance3D = null
var _walk_phase: float = 0.0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity") * 2.5
var _player: Node3D = null
var _weapon_pivot: Node3D = null
var _body_root: Node3D = null
var _anim_player: AnimationPlayer = null
var _current_anim: String = ""
var _nav_agent: NavigationAgent3D = null


func _ready() -> void:
	add_to_group("enemies")
	hp = max_hp
	_spawn_pos = global_position
	_nav_agent = NavigationAgent3D.new()
	_nav_agent.path_desired_distance = 0.6
	_nav_agent.target_desired_distance = 0.8
	add_child(_nav_agent)
	_build_visual()
	_pick_patrol_point()
	if is_final_boss:
		visual.scale = Vector3.ONE * 1.25
		$HPBar.position.y = 3.25
	elif is_boss:
		visual.scale = Vector3.ONE * 1.12
		$HPBar.position.y = 2.75
	_build_telegraph_ring()
	_update_hp_bar()


func _build_telegraph_ring() -> void:
	_telegraph_ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.65; torus.outer_radius = 0.85
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.22, 0.12, 0.85)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	torus.material = mat
	_telegraph_ring.mesh = torus
	_telegraph_ring.position = Vector3(0, 0.12, 0)
	_telegraph_ring.visible = false
	add_child(_telegraph_ring)


func _build_visual() -> void:
	_body_root = Node3D.new()
	visual.add_child(_body_root)

	if enemy_style == "knight":
		var knight_path := "res://assets/models/knight/KnightCharacter.glb"
		if ResourceLoader.exists(knight_path):
			var packed := load(knight_path) as PackedScene
			if packed:
				var inst := packed.instantiate()
				inst.scale = Vector3.ONE * 0.52
				_body_root.add_child(inst)
				var tint := Color(0.32, 0.18, 0.22) if is_final_boss else Color(0.45, 0.48, 0.54)
				_apply_dark_tint(inst, tint)
				_anim_player = _find_anim_player(inst)
				_equip_knight_gear(inst)
				if _anim_player:
					for a_name: String in ["HumanArmature|Idle", "HumanArmature|Idle_swordRight", "HumanArmature|Walking", "HumanArmature|Run", "HumanArmature|Run_swordRight"]:
						if _anim_player.has_animation(a_name):
							_anim_player.get_animation(a_name).loop_mode = Animation.LOOP_LINEAR
					_play_anim("HumanArmature|Idle_swordRight")
				return
	else:
		var glb_path := "res://assets/models/base_basic_shaded.glb"
		if ResourceLoader.exists(glb_path):
			var packed := load(glb_path) as PackedScene
			if packed:
				var inst := packed.instantiate()
				_body_root.add_child(inst)
				_apply_dark_tint(inst, Color(0.58, 0.42, 0.42))

		_weapon_pivot = Node3D.new()
		_weapon_pivot.position = Vector3(-0.44, 1.05, 0.12)
		_body_root.add_child(_weapon_pivot)
		var wp_path := "res://assets/models/knight/Axe_Double.glb"
		if ResourceLoader.exists(wp_path):
			var wp_packed := load(wp_path) as PackedScene
			if wp_packed:
				var wp := wp_packed.instantiate()
				wp.scale = Vector3.ONE * 0.85
				wp.position = Vector3(0, 0.2, 0)
				_weapon_pivot.add_child(wp)


func _equip_knight_gear(inst: Node) -> void:
	var skel := _find_skeleton(inst)
	if not skel:
		return

	var helm_file := "Helmet3.glb" if is_final_boss else ("Helmet2.glb" if is_boss else "Helmet1.glb")
	_attach_to_bone(skel, "Head", "res://assets/models/knight/" + helm_file, Vector3.ONE * 0.01, Vector3(0, 0.001, 0), Vector3.ZERO)
	_attach_to_bone(skel, "Torso", "res://assets/models/knight/ShoulderPads.glb", Vector3.ONE * 0.01, Vector3(0, 0.002, 0), Vector3.ZERO)
	_attach_to_bone(skel, "Palm.R", "res://assets/models/knight/Sword.glb", Vector3.ONE * 0.014, Vector3.ZERO, Vector3(90, 0, 0))


func _attach_to_bone(skel: Skeleton3D, bone: String, path: String, sc: Vector3, pos: Vector3, rot_deg: Vector3) -> void:
	if not ResourceLoader.exists(path) or skel.find_bone(bone) == -1:
		return
	var packed := load(path) as PackedScene
	if not packed:
		return
	var ba := BoneAttachment3D.new()
	ba.bone_name = bone
	skel.add_child(ba)
	var item := packed.instantiate()
	item.scale = sc
	item.position = pos
	item.rotation_degrees = rot_deg
	ba.add_child(item)


func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for c: Node in node.get_children():
		var found := _find_skeleton(c)
		if found:
			return found
	return null


func _find_anim_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for c: Node in node.get_children():
		var found := _find_anim_player(c)
		if found:
			return found
	return null


func _play_anim(anim_name: String, blend: float = 0.15) -> void:
	if not _anim_player or _current_anim == anim_name:
		return
	if _anim_player.has_animation(anim_name):
		_current_anim = anim_name
		_anim_player.play(anim_name, blend)


func _apply_dark_tint(node: Node, tint: Color) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh:
			for s: int in range(mi.mesh.get_surface_count()):
				var base_mat := mi.get_active_material(s)
				if base_mat is StandardMaterial3D:
					var dup := (base_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
					dup.albedo_color = dup.albedo_color * tint
					mi.set_surface_override_material(s, dup)
	for c: Node in node.get_children():
		_apply_dark_tint(c, tint)


func _physics_process(delta: float) -> void:
	if _state == State.DEAD:
		return

	if not is_on_floor():
		velocity.y -= _gravity * delta

	if _player == null:
		var players := get_tree().get_nodes_in_group("player")
		if players.size() > 0:
			_player = players[0]

	_attack_timer = maxf(0.0, _attack_timer - delta)
	_attack_anim_time = maxf(0.0, _attack_anim_time - delta)
	if _telegraph_timer > 0.0:
		_telegraph_timer -= delta
		if _telegraph_timer <= 0.0:
			if _telegraph_ring:
				_telegraph_ring.visible = false
			_execute_attack()

	var dist_to_player := INF
	var player_alive := false
	if is_instance_valid(_player) and _player.has_method("is_alive"):
		player_alive = _player.is_alive()
		if player_alive:
			dist_to_player = global_position.distance_to(_player.global_position)

	if not player_alive:
		_state = State.PATROL
	elif dist_to_player <= attack_range:
		_state = State.ATTACK
	elif dist_to_player <= detect_range:
		_state = State.CHASE
	else:
		_state = State.PATROL

	match _state:
		State.PATROL:
			_do_patrol(delta)
		State.CHASE:
			_do_chase(delta)
		State.ATTACK:
			_do_attack(delta)

	move_and_slide()
	_animate_visual(delta)


func _do_patrol(delta: float) -> void:
	var to_target := _patrol_target - global_position
	to_target.y = 0.0
	if to_target.length() < 0.6:
		velocity.x = move_toward(velocity.x, 0.0, 10.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 10.0 * delta)
		_patrol_wait -= delta
		if _patrol_wait <= 0.0:
			_pick_patrol_point()
	else:
		var dir := to_target.normalized()
		velocity.x = dir.x * (move_speed * 0.65)
		velocity.z = dir.z * (move_speed * 0.65)
		_face_direction(dir, delta)


func _do_chase(delta: float) -> void:
	_nav_agent.target_position = _player.global_position
	var next_p := _nav_agent.get_next_path_position()
	var to_next := next_p - global_position
	to_next.y = 0.0
	if to_next.length_squared() < 0.05:
		to_next = _player.global_position - global_position
		to_next.y = 0.0
	var dir := to_next.normalized()
	velocity.x = dir.x * chase_speed
	velocity.z = dir.z * chase_speed
	_face_direction(dir, delta)


func _do_attack(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 14.0 * delta)
	velocity.z = move_toward(velocity.z, 0.0, 14.0 * delta)
	var to_player := _player.global_position - global_position
	to_player.y = 0.0
	if to_player.length_squared() > 0.01:
		_face_direction(to_player.normalized(), delta)

	if _attack_timer <= 0.0 and _telegraph_timer <= 0.0:
		_attack_timer = attack_cooldown
		_telegraph_timer = 0.38
		_attack_anim_time = 0.55
		if _telegraph_ring:
			_telegraph_ring.visible = true
		if _anim_player:
			_current_anim = ""
			_play_anim("HumanArmature|Run_swordAttack", 0.08)


func _execute_attack() -> void:
	if _state == State.DEAD or not is_instance_valid(_player) or not _player.is_alive():
		return
	if is_ranged:
		var bolt := Projectile3D.new()
		var spawn_p := global_position + Vector3(0, 1.35, 0)
		var target_p := _player.global_position + Vector3(0, 1.0, 0)
		bolt.setup((target_p - spawn_p).normalized(), 17.0, attack_damage, false, global_position)
		get_parent().add_child(bolt)
		bolt.global_position = spawn_p
	else:
		if global_position.distance_to(_player.global_position) <= attack_range + 0.6:
			if _player.has_method("take_damage"):
				_player.take_damage(attack_damage, global_position)


func _face_direction(dir: Vector3, delta: float) -> void:
	var target_yaw := atan2(dir.x, dir.z)
	visual.rotation.y = lerp_angle(visual.rotation.y, target_yaw, 10.0 * delta)


func _animate_visual(delta: float) -> void:
	var horiz := Vector2(velocity.x, velocity.z).length()
	if _anim_player:
		if _attack_anim_time > 0.0:
			return
		if horiz > 3.5:
			_play_anim("HumanArmature|Run_swordRight", 0.15)
		elif horiz > 0.25:
			_play_anim("HumanArmature|Walking", 0.15)
		else:
			_play_anim("HumanArmature|Idle_swordRight", 0.2)
		return

	if not _body_root:
		return
	if horiz > 0.2:
		_walk_phase += delta * (12.5 if horiz > 3.5 else 9.0)
		_body_root.position.y = absf(sin(_walk_phase)) * 0.075
		_body_root.rotation.z = sin(_walk_phase) * 0.055
		_body_root.rotation.x = deg_to_rad(10.0 if horiz > 3.5 else 5.0)
	else:
		_body_root.position.y = lerp(_body_root.position.y, 0.0, 10.0 * delta)
		_body_root.rotation.z = lerp(_body_root.rotation.z, 0.0, 10.0 * delta)
		_body_root.rotation.x = lerp(_body_root.rotation.x, 0.0, 10.0 * delta)

	if _weapon_pivot:
		if _attack_anim_time > 0.0:
			var swing := sin((1.0 - _attack_anim_time / 0.50) * PI)
			_weapon_pivot.rotation.x = lerpf(-0.3, 1.85, swing)
		else:
			_weapon_pivot.rotation.x = lerp(_weapon_pivot.rotation.x, -0.25, 12.0 * delta)


func take_damage(amount: float, from_pos: Vector3, is_crit: bool = false) -> void:
	if _state == State.DEAD:
		return
	hp = maxf(0.0, hp - amount)
	_update_hp_bar()
	_spawn_damage_number(int(round(amount)), is_crit)

	var kb := global_position - from_pos
	kb.y = 0.0
	if kb.length_squared() > 0.001:
		kb = kb.normalized() * 4.5
		velocity.x += kb.x
		velocity.z += kb.z

	if hp <= 0.0:
		_die()


func _spawn_damage_number(dmg: int, is_crit: bool) -> void:
	var lbl := Label3D.new()
	lbl.text = "%d!" % dmg if is_crit else "%d" % dmg
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.font_size = 56 if is_crit else 40
	lbl.modulate = Color(1.0, 0.82, 0.18) if is_crit else Color(1.0, 0.35, 0.28)
	lbl.outline_modulate = Color(0.05, 0.05, 0.05)
	lbl.outline_size = 8
	get_parent().add_child(lbl)
	lbl.global_position = global_position + Vector3(randf_range(-0.3, 0.3), 2.1, randf_range(-0.3, 0.3))

	var tw := create_tween()
	tw.tween_property(lbl, "global_position:y", lbl.global_position.y + 1.15, 0.65)
	tw.parallel().tween_property(lbl, "modulate:a", 0.0, 0.65)
	tw.tween_callback(lbl.queue_free)


func _die() -> void:
	_state = State.DEAD
	$CollisionShape3D.set_deferred("disabled", true)
	$HPBar.visible = false
	emit_signal("died", self, is_boss, is_final_boss, global_position)

	if _anim_player and _anim_player.has_animation("HumanArmature|Death"):
		_current_anim = ""
		_play_anim("HumanArmature|Death", 0.1)
		var tw := create_tween()
		tw.tween_interval(2.2)
		tw.tween_callback(queue_free)
	else:
		var tw := create_tween()
		tw.tween_property(visual, "rotation:x", deg_to_rad(-88.0), 0.35)
		tw.parallel().tween_property(visual, "position:y", 0.25, 0.35)
		tw.tween_interval(1.6)
		tw.tween_callback(queue_free)


func _update_hp_bar() -> void:
	var ratio := clampf(hp / max_hp, 0.0, 1.0)
	hp_bar_fill.scale.x = maxf(0.001, ratio)
	hp_bar_fill.position.x = -(1.0 - ratio) * 0.55


func _pick_patrol_point() -> void:
	var angle := randf() * TAU
	var dist := randf_range(1.5, patrol_radius)
	_patrol_target = _spawn_pos + Vector3(cos(angle) * dist, 0.0, sin(angle) * dist)
	_patrol_wait = randf_range(1.0, 2.8)
