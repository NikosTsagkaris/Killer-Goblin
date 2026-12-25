extends CharacterBody3D

signal died(enemy: Node3D, is_boss: bool, is_final_boss: bool, drop_pos: Vector3)

enum State { PATROL, CHASE, ATTACK, DEAD }

@export var enemy_name: String = "Castle Knight"
@export var enemy_style: String = "knight" # "knight" or "wizard"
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
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity") * 2.5
var _player: Node3D = null
var _body_root: Node3D = null
var _anim_player: AnimationPlayer = null
var _skeleton: Skeleton3D = null
var _root_bones: Array[int] = []
var _root_rest_positions: Dictionary = {}
var _current_anim: String = ""
var _nav_agent: NavigationAgent3D = null


func _ready() -> void:
	add_to_group("enemies")
	is_ranged = (enemy_style == "wizard")
	if is_ranged:
		detect_range = maxf(detect_range, 16.0)
		attack_range = maxf(attack_range, 12.0)
	else:
		attack_range = 2.2
	hp = max_hp
	_spawn_pos = global_position
	_nav_agent = NavigationAgent3D.new()
	_nav_agent.path_desired_distance = 0.6
	_nav_agent.target_desired_distance = 0.8
	add_child(_nav_agent)

	_build_visual()
	_pick_patrol_point()
	if is_final_boss:
		visual.scale = Vector3.ONE * 1.35
		$HPBar.position.y = 3.45
	elif is_boss:
		visual.scale = Vector3.ONE * 1.18
		$HPBar.position.y = 2.95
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

	var base_dir := "res://assets/models/wizard" if enemy_style == "wizard" else "res://assets/models/goblin_armed"
	var idle_path := base_dir + "/idle.glb"
	if not ResourceLoader.exists(idle_path):
		return
	var packed := load(idle_path) as PackedScene
	if not packed:
		return
	var inst := packed.instantiate()
	inst.scale = Vector3.ONE * 2.05
	inst.rotation_degrees.y = -90.0
	_body_root.add_child(inst)

	if is_final_boss:
		_apply_dark_tint(inst, Color(0.55, 0.30, 0.35))
	elif is_boss:
		_apply_dark_tint(inst, Color(0.75, 0.65, 0.65))

	_skeleton = _find_skeleton(inst)
	if _skeleton:
		for b_name: String in ["Root", "Hip", "Hips", "Pelvis"]:
			var idx := _skeleton.find_bone(b_name)
			if idx != -1 and not _root_bones.has(idx):
				_root_bones.append(idx)
				_root_rest_positions[idx] = _skeleton.get_bone_rest(idx).origin
		if not _skeleton.skeleton_updated.is_connected(_lock_skeleton_in_place):
			_skeleton.skeleton_updated.connect(_lock_skeleton_in_place)

	_anim_player = _find_anim_player(inst)
	if _anim_player:
		var lib := _anim_player.get_animation_library("")
		var extra_clips := {
			"walk": base_dir + "/walk.glb",
			"run": base_dir + "/run.glb",
			"fall": base_dir + "/fall.glb",
		}
		if ResourceLoader.exists(base_dir + "/hit.glb"):
			extra_clips["slash"] = base_dir + "/hit.glb"
		elif ResourceLoader.exists(base_dir + "/cast.glb"):
			extra_clips["slash"] = base_dir + "/cast.glb"
		for anim_name: String in extra_clips.keys():
			var p: String = extra_clips[anim_name]
			if ResourceLoader.exists(p):
				var apack := load(p) as PackedScene
				if apack:
					var tmp := apack.instantiate()
					var tmp_ap := _find_anim_player(tmp)
					if tmp_ap:
						var src_name := anim_name
						if not tmp_ap.has_animation(src_name) and tmp_ap.get_animation_list().size() > 0:
							src_name = tmp_ap.get_animation_list()[0]
						if tmp_ap.has_animation(src_name):
							var anim_copy := tmp_ap.get_animation(src_name).duplicate() as Animation
							_strip_root_motion(anim_copy)
							lib.add_animation(anim_name, anim_copy)
					tmp.free()
		for loop_name: String in ["idle", "walk", "run"]:
			if _anim_player.has_animation(loop_name):
				_anim_player.get_animation(loop_name).loop_mode = Animation.LOOP_LINEAR
		_play_anim("idle", 0.0)


func _strip_root_motion(anim: Animation) -> void:
	for t: int in range(anim.get_track_count() - 1, -1, -1):
		if anim.track_get_type(t) == Animation.TYPE_POSITION_3D:
			var path_str := String(anim.track_get_path(t))
			if path_str.ends_with("Hip") or path_str.ends_with("Hips") or path_str.ends_with("Pelvis") or path_str.ends_with("Root") or path_str.ends_with("Armature"):
				anim.remove_track(t)


func _lock_skeleton_in_place() -> void:
	if not _skeleton:
		return
	for idx: int in _root_bones:
		_skeleton.set_bone_pose_position(idx, _root_rest_positions[idx])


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


func _play_anim(anim_name: String, blend: float = 0.14) -> void:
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
	_animate_visual()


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
		_current_anim = ""
		_play_anim("slash", 0.08)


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


func _animate_visual() -> void:
	if _attack_anim_time > 0.0:
		return
	var horiz := Vector2(velocity.x, velocity.z).length()
	if horiz > 3.5:
		_play_anim("run", 0.14)
	elif horiz > 0.2:
		_play_anim("walk", 0.14)
	else:
		_play_anim("idle", 0.18)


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

	_current_anim = ""
	_play_anim("fall", 0.1)

	var tw := create_tween()
	tw.tween_interval(2.2)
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
