extends CharacterBody3D

signal died(enemy: Node3D, is_boss: bool, is_final_boss: bool, drop_pos: Vector3)

enum State { PATROL, CHASE, ATTACK, DEAD, CINEMATIC }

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
var _lod_tick: int = 0
var _boss_intro_done: bool = false
var _boss_waiting_for_climb: bool = false
var _boss_phase2: bool = false
var _boss_attack_count: int = 0
var _boss_volley_cd: float = 0.0
var _boss_aura: OmniLight3D = null

static var _anim_cache: Dictionary = {}


func _ready() -> void:
	add_to_group("enemies")
	is_ranged = (enemy_style == "wizard" or enemy_style == "necromancer")
	if is_ranged:
		detect_range = maxf(detect_range, 16.5)
		attack_range = maxf(attack_range, 12.5)
	elif enemy_style == "berserker":
		attack_range = 2.4
		chase_speed = maxf(chase_speed, 5.6)
		attack_cooldown = minf(attack_cooldown, 0.95)
	elif enemy_style == "juggernaut":
		attack_range = 2.6
		chase_speed = minf(chase_speed, 3.8)
	elif enemy_style == "skeleton":
		attack_range = 2.3
		chase_speed = maxf(chase_speed, 4.9)
		attack_cooldown = minf(attack_cooldown, 1.15)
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
		$HPBar.position.y = 4.15
		if ResourceLoader.exists("res://assets/models/boss/dark_knight_boss.glb"):
			var cap := $CollisionShape3D.shape as CapsuleShape3D
			if cap:
				cap.radius = 0.72
				cap.height = 3.2
				$CollisionShape3D.position.y = 1.6
		else:
			visual.scale = Vector3.ONE * 1.35
			$HPBar.position.y = 3.45
	elif enemy_style == "juggernaut":
		visual.scale = Vector3.ONE * 1.28
		$HPBar.position.y = 3.05
	elif enemy_style == "berserker":
		visual.scale = Vector3.ONE * 1.08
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

	if is_final_boss and ResourceLoader.exists("res://assets/models/boss/dark_knight_boss.glb"):
		_build_custom_boss_visual("res://assets/models/boss/dark_knight_boss.glb")
		return

	var custom_mob_path := "res://assets/models/mobs/%s.glb" % enemy_style
	if ResourceLoader.exists(custom_mob_path):
		var sc := 2.65 if enemy_style == "juggernaut" else 2.05
		_build_custom_mob_visual(custom_mob_path, sc)
		return

	var base_dir := "res://assets/models/wizard" if (enemy_style == "wizard" or enemy_style == "necromancer") else "res://assets/models/goblin_armed"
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
	elif enemy_style == "berserker":
		_apply_dark_tint(inst, Color(0.95, 0.35, 0.30))
	elif enemy_style == "necromancer":
		_apply_dark_tint(inst, Color(0.55, 0.35, 0.85))
	elif enemy_style == "juggernaut":
		_apply_dark_tint(inst, Color(0.45, 0.48, 0.56))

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
			var cache_key := base_dir + ":" + anim_name
			if _anim_cache.has(cache_key):
				lib.add_animation(anim_name, (_anim_cache[cache_key] as Animation).duplicate() as Animation)
				continue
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
							_anim_cache[cache_key] = anim_copy
							lib.add_animation(anim_name, anim_copy.duplicate() as Animation)
					tmp.free()
		for loop_name: String in ["idle", "walk", "run"]:
			if _anim_player.has_animation(loop_name):
				_anim_player.get_animation(loop_name).loop_mode = Animation.LOOP_LINEAR
		_play_anim("idle", 0.0)


func _build_custom_mob_visual(glb_path: String, sc: float) -> void:
	var packed := load(glb_path) as PackedScene
	if not packed:
		return
	var inst := packed.instantiate() as Node3D
	inst.scale = Vector3.ONE * sc
	inst.rotation_degrees.y = 0.0
	_body_root.add_child(inst)

	_skeleton = _find_skeleton(inst)
	if _skeleton:
		for b_name: String in ["Root", "Hip", "Hips", "Pelvis", "mixamorig:Hips"]:
			var idx := _skeleton.find_bone(b_name)
			if idx != -1 and not _root_bones.has(idx):
				_root_bones.append(idx)
				_root_rest_positions[idx] = _skeleton.get_bone_rest(idx).origin
		if not _skeleton.skeleton_updated.is_connected(_lock_skeleton_in_place):
			_skeleton.skeleton_updated.connect(_lock_skeleton_in_place)

	_anim_player = _find_anim_player(inst)
	if _anim_player:
		var lib := _anim_player.get_animation_library("")
		var mapping := {
			"idle": "standing_relax",
			"walk": "walk",
			"run": "run",
			"slash": "slash",
			"fall": "fall",
		}
		for target_name: String in mapping.keys():
			var src_name: String = mapping[target_name]
			if target_name == "idle" and not _anim_player.has_animation(src_name) and _anim_player.has_animation("walk"):
				src_name = "walk"
			if _anim_player.has_animation(src_name) and not _anim_player.has_animation(target_name):
				var anim_copy := _anim_player.get_animation(src_name).duplicate() as Animation
				_strip_root_motion(anim_copy)
				lib.add_animation(target_name, anim_copy)
		for anim_n: String in _anim_player.get_animation_list():
			var a := _anim_player.get_animation(anim_n)
			if a:
				_strip_root_motion(a)
		for loop_name: String in ["idle", "walk", "run", "standing_relax"]:
			if _anim_player.has_animation(loop_name):
				_anim_player.get_animation(loop_name).loop_mode = Animation.LOOP_LINEAR
		_play_anim("idle", 0.0)


func _build_custom_boss_visual(glb_path: String) -> void:
	var packed := load(glb_path) as PackedScene
	if not packed:
		return
	var inst := packed.instantiate() as Node3D
	inst.scale = Vector3.ONE * 3.35
	inst.rotation_degrees.y = 0.0
	_body_root.add_child(inst)

	_boss_aura = OmniLight3D.new()
	_boss_aura.light_color = Color(0.95, 0.24, 0.12)
	_boss_aura.light_energy = 2.4
	_boss_aura.omni_range = 10.0
	_boss_aura.position = Vector3(0, 2.2, 0.4)
	_body_root.add_child(_boss_aura)

	_skeleton = _find_skeleton(inst)
	if _skeleton:
		for b_name: String in ["Root", "Hip", "Hips", "Pelvis", "mixamorig:Hips"]:
			var idx := _skeleton.find_bone(b_name)
			if idx != -1 and not _root_bones.has(idx):
				_root_bones.append(idx)
				_root_rest_positions[idx] = _skeleton.get_bone_rest(idx).origin
		if not _skeleton.skeleton_updated.is_connected(_lock_skeleton_in_place):
			_skeleton.skeleton_updated.connect(_lock_skeleton_in_place)

	_anim_player = _find_anim_player(inst)
	if _anim_player:
		var lib := _anim_player.get_animation_library("")
		var mapping := {
			"idle": "standing_relax",
			"walk": "Make the character run",
			"run": "Make the character run",
			"roar": "angry_02",
			"slash": "slash",
		}
		for target_name: String in mapping.keys():
			var src_name: String = mapping[target_name]
			if _anim_player.has_animation(src_name) and not _anim_player.has_animation(target_name):
				var anim_copy := _anim_player.get_animation(src_name).duplicate() as Animation
				_strip_root_motion(anim_copy)
				lib.add_animation(target_name, anim_copy)
		for anim_n: String in _anim_player.get_animation_list():
			var a := _anim_player.get_animation(anim_n)
			if a:
				_strip_root_motion(a)
		for loop_name: String in ["idle", "walk", "run", "standing_relax", "Make the character run"]:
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


# Main AI loop: handles cinematic freeze, boss 2nd-floor wait, distance LOD, and combat states
func _physics_process(delta: float) -> void:
	if _state == State.DEAD:
		return
	if _state == State.CINEMATIC:
		velocity = Vector3.ZERO
		move_and_slide()
		return

	if not is_on_floor():
		velocity.y -= _gravity * delta

	if _player == null:
		var players := get_tree().get_nodes_in_group("player")
		if players.size() > 0:
			_player = players[0]

	_attack_timer = maxf(0.0, _attack_timer - delta)
	_attack_anim_time = maxf(0.0, _attack_anim_time - delta)
	_boss_volley_cd = maxf(0.0, _boss_volley_cd - delta)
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

	# Final Boss waits at his throne and triggers intro cinematic when player arrives on 2nd floor
	if is_final_boss and not _boss_intro_done:
		if player_alive and dist_to_player <= 18.0 and absf(global_position.y - _player.global_position.y) < 2.2:
			_start_boss_cinematic()
		else:
			velocity = Vector3.ZERO
			move_and_slide()
			_play_anim("idle", 0.2)
		return

	# After cinematic, keep Final Boss immobile on 2nd floor until player finishes climbing up
	if is_final_boss and _boss_waiting_for_climb:
		if player_alive and absf(global_position.y - _player.global_position.y) < 2.2:
			_boss_waiting_for_climb = false
			_boss_volley_cd = 1.5
		else:
			velocity = Vector3.ZERO
			move_and_slide()
			_play_anim("idle", 0.2)
			return

	# Distance culling & AI throttling for far-away enemies
	var show_visual := dist_to_player <= 80.0 or not player_alive or is_final_boss
	if visual.visible != show_visual:
		visual.visible = show_visual
		$HPBar.visible = show_visual
	if dist_to_player > 55.0 and player_alive and not is_final_boss:
		_lod_tick += 1
		if _lod_tick % 6 != 0:
			return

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
			if is_final_boss and _boss_volley_cd <= 0.0 and dist_to_player > 6.5 and dist_to_player <= 18.0:
				_boss_shadow_volley()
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
	if is_final_boss:
		_boss_attack_count += 1
		if _boss_attack_count % 3 == 0:
			_boss_shockwave_slam()
			return
		if global_position.distance_to(_player.global_position) <= attack_range + 0.9:
			if _player.has_method("take_damage"):
				_player.take_damage(attack_damage, global_position)
		return
	if is_ranged:
		var spawn_p := global_position + Vector3(0, 1.35, 0)
		var target_p := _player.global_position + Vector3(0, 1.0, 0)
		var base_dir := (target_p - spawn_p).normalized()
		if enemy_style == "necromancer":
			for ang_deg: float in [-8.0, 8.0]:
				var bolt := Projectile3D.new()
				bolt.setup(base_dir.rotated(Vector3.UP, deg_to_rad(ang_deg)), 16.5, attack_damage * 0.75, false, global_position)
				get_parent().add_child(bolt)
				bolt.global_position = spawn_p
		else:
			var bolt := Projectile3D.new()
			bolt.setup(base_dir, 17.0, attack_damage, false, global_position)
			get_parent().add_child(bolt)
			bolt.global_position = spawn_p
	else:
		if global_position.distance_to(_player.global_position) <= attack_range + 0.6:
			if _player.has_method("take_damage"):
				_player.take_damage(attack_damage, global_position)


# Play 3.2s camera pan & roar intro when player reaches the Boss Sanctum 2nd floor
func _start_boss_cinematic() -> void:
	_boss_intro_done = true
	_state = State.CINEMATIC
	var to_p := (_player.global_position - global_position)
	to_p.y = 0.0
	if to_p.length_squared() > 0.01:
		visual.rotation.y = atan2(to_p.x, to_p.z)

	var was_active: bool = bool(_player.get("gameplay_active"))
	_player.set("gameplay_active", false)

	var prev_cam := get_viewport().get_camera_3d()
	var cine_cam := Camera3D.new()
	cine_cam.fov = 56.0
	get_parent().add_child(cine_cam)
	var start_pos := prev_cam.global_position if prev_cam else (_player.global_position + Vector3(0, 2.5, 3.0))
	var focus_pt := global_position + Vector3(0, 2.35, 0)
	var close_pos := global_position + to_p.normalized() * 5.2 + Vector3(1.6, 2.1, 0.0)
	cine_cam.global_position = start_pos
	cine_cam.look_at(focus_pt, Vector3.UP)
	cine_cam.current = true

	_current_anim = ""
	_play_anim("roar", 0.1)
	if is_instance_valid(_player) and _player.get("sfx"):
		_player.get("sfx").play("roar", 0.04, -1.0)

	var hud := get_parent().get_node_or_null("HUD")
	if hud and hud.has_method("show_boss_intro"):
		hud.show_boss_intro(enemy_name.to_upper(), "Warden of the Fallen Citadel", 3.2)

	var tw := create_tween()
	tw.tween_property(cine_cam, "global_position", close_pos, 1.35).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_method(func(_t: float) -> void:
		if is_instance_valid(cine_cam):
			cine_cam.look_at(focus_pt, Vector3.UP)
	, 0.0, 1.0, 1.35)
	tw.tween_interval(1.25)
	tw.tween_property(cine_cam, "global_position", start_pos, 0.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(func() -> void:
		if is_instance_valid(prev_cam):
			prev_cam.current = true
		if is_instance_valid(cine_cam):
			cine_cam.queue_free()
		if is_instance_valid(_player):
			_player.set("gameplay_active", was_active)
		if _state == State.CINEMATIC:
			_boss_volley_cd = 2.5
			_boss_waiting_for_climb = is_instance_valid(_player) and absf(global_position.y - _player.global_position.y) >= 2.2
			_state = State.CHASE
	)


func _boss_shockwave_slam() -> void:
	var ring := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = 0.8; tor.outer_radius = 1.15
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.22, 0.08, 0.9)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tor.material = mat
	ring.mesh = tor
	get_parent().add_child(ring)
	ring.global_position = global_position + Vector3(0, 0.2, 0)
	var tw := create_tween()
	tw.tween_property(ring, "scale", Vector3(5.2, 1.0, 5.2), 0.35).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(mat, "albedo_color:a", 0.0, 0.35)
	tw.tween_callback(ring.queue_free)
	if is_instance_valid(_player) and global_position.distance_to(_player.global_position) <= 5.5:
		if _player.has_method("add_camera_shake"):
			_player.add_camera_shake(0.85)
		if _player.has_method("take_damage"):
			_player.take_damage(attack_damage * 0.9, global_position)


func _boss_shadow_volley() -> void:
	_boss_volley_cd = 2.6 if _boss_phase2 else 3.8
	_attack_anim_time = 0.55
	_current_anim = ""
	_play_anim("slash", 0.08)
	var spawn_p := global_position + Vector3(0, 2.1, 0)
	var base_dir := ((_player.global_position + Vector3(0, 1.0, 0)) - spawn_p).normalized()
	for ang_deg: float in [-14.0, 0.0, 14.0]:
		var bolt := Projectile3D.new()
		var dir := base_dir.rotated(Vector3.UP, deg_to_rad(ang_deg))
		bolt.setup(dir, 18.0, attack_damage * 0.65, false, global_position)
		get_parent().add_child(bolt)
		bolt.global_position = spawn_p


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


# Apply damage, spawn floating numbers/sparks, and apply knockback (ignored during cinematic)
func take_damage(amount: float, from_pos: Vector3, is_crit: bool = false) -> void:
	if _state == State.DEAD or _state == State.CINEMATIC or (is_final_boss and _boss_waiting_for_climb):
		return
	hp = maxf(0.0, hp - amount)
	_update_hp_bar()
	_spawn_damage_number(int(round(amount)), is_crit)
	_spawn_hit_sparks(is_crit)
	_play_hit_reaction(is_crit)

	var kb := global_position - from_pos
	kb.y = 0.0
	if kb.length_squared() > 0.001:
		var kb_mult := 0.15 if is_final_boss else (0.3 if enemy_style == "juggernaut" else 1.0)
		kb = kb.normalized() * 4.5 * kb_mult
		velocity.x += kb.x
		velocity.z += kb.z

	if is_final_boss and not _boss_phase2 and hp > 0.0 and hp <= max_hp * 0.5:
		_boss_phase2 = true
		chase_speed *= 1.2
		attack_cooldown *= 0.76
		attack_damage *= 1.25
		_current_anim = ""
		_play_anim("roar", 0.08)
		if is_instance_valid(_player) and _player.get("sfx"):
			_player.get("sfx").play("roar", 0.04, 0.0)
		if _boss_aura:
			_boss_aura.light_energy = 4.5
			_boss_aura.omni_range = 14.0
		if is_instance_valid(_player) and _player.has_method("add_camera_shake"):
			_player.add_camera_shake(0.55)
		var hud := get_parent().get_node_or_null("HUD")
		if hud and hud.has_method("show_loot_toast"):
			hud.show_loot_toast("DREAD LORD MALAKOR ENRAGED — PHASE II!")

	if hp <= 0.0:
		_die()


func _play_hit_reaction(is_crit: bool) -> void:
	if is_instance_valid(_body_root):
		var tw := create_tween()
		var tilt := deg_to_rad(-18.0 if is_crit else -11.0)
		var sq := Vector3(1.14, 0.86, 1.14) if is_crit else Vector3(1.08, 0.92, 1.08)
		tw.tween_property(_body_root, "rotation:x", tilt, 0.06).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(_body_root, "scale", sq, 0.06)
		tw.tween_property(_body_root, "rotation:x", 0.0, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(_body_root, "scale", Vector3.ONE, 0.14)


func _spawn_hit_sparks(is_crit: bool) -> void:
	var p := CPUParticles3D.new()
	p.emitting = true
	p.one_shot = true
	p.explosiveness = 0.92
	p.amount = 14 if is_crit else 8
	p.lifetime = 0.32
	p.direction = Vector3(0, 1, 0)
	p.spread = 85.0
	p.initial_velocity_min = 3.2
	p.initial_velocity_max = 6.5
	p.gravity = Vector3(0, -14.0, 0)
	var sm := SphereMesh.new()
	sm.radius = 0.06 if is_crit else 0.04
	sm.height = sm.radius * 2.0
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.85, 0.22) if is_crit else Color(1.0, 0.38, 0.18)
	sm.material = mat
	p.mesh = sm
	get_parent().add_child(p)
	p.global_position = global_position + Vector3(0, 1.35, 0)
	get_tree().create_timer(0.5).timeout.connect(p.queue_free)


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
