extends CharacterBody3D

## WoW / Neverwinter-style 3rd-person over-the-head character controller
## with procedural walk/run animation, 3D weapon, Dodge Roll, MMO skills, and upgrades.

signal stats_changed(hp: float, max_hp: float, stamina: float, max_stamina: float, gold: int, has_key: bool)
signal xp_changed(xp: int, xp_needed: int, level: int)
signal level_up(new_level: int)
signal cooldowns_updated(cd1: float, max1: float, cd2: float, max2: float, cd3: float, max3: float, cd4: float, max4: float, cd5: float, max5: float)
signal combo_changed(combo_count: int)
signal interact_prompt_changed(prompt_text: String)
signal target_hit(enemy: Node3D)
signal open_shop_requested
signal player_died

@export_group("Movement")
@export var walk_speed: float = 3.2
@export var sprint_speed: float = 7.0
@export var jump_velocity: float = 8.4
@export var gravity_multiplier: float = 2.5
@export var fall_gravity_multiplier: float = 3.2
@export var air_control: float = 0.45
@export var rotation_speed: float = 12.0
@export var acceleration: float = 14.0
@export var deceleration: float = 16.0

@export_group("Combat & Stats")
@export var max_hp: float = 100.0
@export var max_stamina: float = 100.0
@export var stamina_regen: float = 18.0
@export var sprint_stamina_cost: float = 12.0

@export_group("Camera (WoW / Neverwinter)")
@export var mouse_sensitivity: float = 0.25
@export var min_pitch_deg: float = -65.0
@export var max_pitch_deg: float = 25.0
@export var default_pitch_deg: float = -20.0
@export var min_zoom: float = 2.2
@export var max_zoom: float = 11.0
@export var default_zoom: float = 4.8
@export var zoom_step: float = 0.6
@export var zoom_smooth: float = 10.0

@export_group("Procedural Walk Animation")
@export var step_frequency: float = 10.5
@export var step_bob_height: float = 0.085
@export var step_sway_x: float = 0.045
@export var step_roll_deg: float = 4.5
@export var step_yaw_deg: float = 5.0
@export var forward_lean_deg: float = 8.0
@export var idle_breath_speed: float = 2.2
@export var idle_breath_amount: float = 0.015

@onready var visual_pivot: Node3D = $VisualPivot
@onready var model_node: Node3D = $VisualPivot/Model
@onready var camera_pivot: Node3D = $CameraPivot
@onready var spring_arm: SpringArm3D = $CameraPivot/SpringArm3D
@onready var camera: Camera3D = $CameraPivot/SpringArm3D/Camera3D
@onready var dust_particles: CPUParticles3D = $FootstepDust

var hp: float = 100.0
var stamina: float = 100.0
var gold: int = 0
var level: int = 1
var xp: int = 0
const MAX_LEVEL := 10
var shop_dmg_lv: int = 0
var shop_armor_lv: int = 0
var shop_stamina_lv: int = 0
const MAX_SHOP_LV := 5
var has_keep_key: bool = false
var has_throne_key: bool = false
var bonus_damage: float = 0.0
var gameplay_active: bool = false
var difficulty: String = "normal"
var sfx: SfxManager = null

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _yaw_deg: float = 0.0
var _pitch_deg: float = -20.0
var _target_zoom: float = 4.8
var _walk_phase: float = 0.0
var _last_step_half: int = 0
var _idle_phase: float = 0.0
var _left_dragging: bool = false
var _right_dragging: bool = false
var _was_on_floor: bool = true
var _land_squash: float = 0.0
var _run_toggled: bool = false
var _spawn_pos: Vector3
var _dead: bool = false

var _cd1: float = 0.0
var _cd2: float = 0.0
var _cd3: float = 0.0
var _cd4: float = 0.0
var _cd5: float = 0.0
const CD1_MAX := 0.55
const CD2_MAX := 3.5
const CD3_MAX := 8.0
const CD4_MAX := 1.8
const CD5_MAX := 1.2
var _combo: int = 0
var _combo_timer: float = 0.0
var _cam_shake: float = 0.0
var _spin_time: float = 0.0
var _swing_time: float = 0.0
var _dodge_time: float = 0.0
var _invuln_time: float = 0.0
var _basic_step: int = 0
var _basic_cd: float = 0.0
var _locked_target: Node3D = null
var _lock_ring: MeshInstance3D = null
var _rt_held: bool = false
var _dodge_dir: Vector3 = Vector3.ZERO
var _nearest_interactable: Node = null
var _weapon_pivot: Node3D = null
var _roll_pivot: Node3D = null
var _anim_player: AnimationPlayer = null
var _skeleton: Skeleton3D = null
var _root_bones: Array[int] = []
var _root_rest_positions: Dictionary = {}
var _current_anim: String = ""
var _hurt_time: float = 0.0
var _attack_anim_time: float = 0.0


func _ready() -> void:
	add_to_group("player")
	_spawn_pos = global_position
	hp = max_hp
	stamina = max_stamina
	_pitch_deg = default_pitch_deg
	floor_snap_length = 0.35
	_target_zoom = 4.6
	spring_arm.spring_length = 4.6
	camera_pivot.position = Vector3(0.0, 2.08, 0.0)
	_setup_roll_pivot()
	model_node.rotation_degrees.y = -90.0
	visual_pivot.rotation.y = PI
	_apply_camera_rotation()
	_setup_skeletal_animations()
	_build_weapon()
	_build_lock_ring()
	_emit_stats()


func _setup_skeletal_animations() -> void:
	_skeleton = _find_skeleton(model_node)
	if _skeleton:
		for b_name: String in ["Root", "Hip", "Hips", "Pelvis"]:
			var idx := _skeleton.find_bone(b_name)
			if idx != -1 and not _root_bones.has(idx):
				_root_bones.append(idx)
				_root_rest_positions[idx] = _skeleton.get_bone_rest(idx).origin
		if _root_bones.is_empty() and _skeleton.get_bone_count() > 0:
			_root_bones.append(0)
			_root_rest_positions[0] = _skeleton.get_bone_rest(0).origin
		if not _skeleton.skeleton_updated.is_connected(_lock_skeleton_in_place):
			_skeleton.skeleton_updated.connect(_lock_skeleton_in_place)

	_anim_player = _find_anim_player(model_node)
	if not _anim_player:
		return
	var lib := _anim_player.get_animation_library("")
	var extra_clips := {
		"walk": "res://assets/models/goblin_walk.glb",
		"run": "res://assets/models/goblin_run.glb",
		"hurt": "res://assets/models/goblin_hit.glb",
		"fall": "res://assets/models/goblin_fall.glb",
	}
	for anim_name: String in extra_clips.keys():
		var path: String = extra_clips[anim_name]
		if ResourceLoader.exists(path):
			var packed := load(path) as PackedScene
			if packed:
				var tmp := packed.instantiate()
				var tmp_ap := _find_anim_player(tmp)
				if tmp_ap and tmp_ap.has_animation(anim_name):
					var anim_copy := tmp_ap.get_animation(anim_name).duplicate() as Animation
					_strip_horizontal_root_motion(anim_copy)
					lib.add_animation(anim_name, anim_copy)
				tmp.free()
	for loop_name: String in ["idle", "walk", "run"]:
		if _anim_player.has_animation(loop_name):
			_anim_player.get_animation(loop_name).loop_mode = Animation.LOOP_LINEAR
	_play_anim("idle", 0.0)


func _setup_roll_pivot() -> void:
	_roll_pivot = Node3D.new()
	_roll_pivot.name = "RollPivot"
	_roll_pivot.position = Vector3(0.0, 0.95, 0.0)
	visual_pivot.add_child(_roll_pivot)
	visual_pivot.remove_child(model_node)
	_roll_pivot.add_child(model_node)
	model_node.position = Vector3(0.0, -0.95, 0.0)


func _strip_horizontal_root_motion(anim: Animation) -> void:
	for t: int in range(anim.get_track_count() - 1, -1, -1):
		if anim.track_get_type(t) == Animation.TYPE_POSITION_3D:
			var path_str := String(anim.track_get_path(t))
			if path_str.ends_with("Hip") or path_str.ends_with("Hips") or path_str.ends_with("Pelvis") or path_str.ends_with("Root") or path_str.ends_with("Armature"):
				anim.remove_track(t)


func _play_anim(anim_name: String, blend: float = 0.14) -> void:
	if not _anim_player or _current_anim == anim_name:
		return
	if _anim_player.has_animation(anim_name):
		_current_anim = anim_name
		_anim_player.play(anim_name, blend)


func _build_lock_ring() -> void:
	_lock_ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.55; torus.outer_radius = 0.70
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.85, 0.25, 0.9)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	torus.material = mat
	_lock_ring.mesh = torus
	_lock_ring.visible = false
	add_child(_lock_ring)


func _build_weapon() -> void:
	var skel := _find_skeleton(model_node)
	var sw_path := "res://assets/models/knight/Sword.glb"
	if skel and skel.find_bone("R_Hand") != -1 and ResourceLoader.exists(sw_path):
		var ba := BoneAttachment3D.new()
		ba.bone_name = "R_Hand"
		skel.add_child(ba)
		_weapon_pivot = Node3D.new()
		ba.add_child(_weapon_pivot)
		var packed := load(sw_path) as PackedScene
		if packed:
			var inst := packed.instantiate()
			inst.scale = Vector3.ONE * 0.08
			inst.position = Vector3(0, 0.03, 0.01)
			inst.rotation_degrees = Vector3(-90, 0, 15)
			_weapon_pivot.add_child(inst)
			return


func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for c: Node in node.get_children():
		var found := _find_skeleton(c)
		if found:
			return found
	return null


func is_alive() -> bool:
	return not _dead


func _unhandled_input(event: InputEvent) -> void:
	if _dead or not gameplay_active:
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			if Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
				Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
			else:
				_try_select_enemy_at_aim()
				_try_basic_cast()
		elif mb.button_index == MOUSE_BUTTON_MIDDLE and mb.pressed:
			_toggle_lock_on()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_target_zoom = clamp(_target_zoom - zoom_step, min_zoom, max_zoom)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_target_zoom = clamp(_target_zoom + zoom_step, min_zoom, max_zoom)

	elif event is InputEventKey or event is InputEventJoypadButton:
		var is_pressed := (event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo) or (event is InputEventJoypadButton and (event as InputEventJoypadButton).pressed)
		if is_pressed:
			var is_f := event is InputEventKey and (event as InputEventKey).physical_keycode == KEY_F
			var is_ctrl := event is InputEventKey and (event as InputEventKey).physical_keycode == KEY_CTRL
			if event.is_action_pressed("toggle_run"):
				_run_toggled = not _run_toggled
			elif event.is_action_pressed("lock_on"):
				_toggle_lock_on()
			elif event.is_action_pressed("skill_cleave") or is_f:
				_try_skill_cleave()
			elif event.is_action_pressed("skill_whirlwind"):
				_try_skill_whirlwind()
			elif event.is_action_pressed("skill_heal"):
				_try_skill_heal()
			elif event.is_action_pressed("dodge") or is_ctrl:
				_try_dodge()
			elif event.is_action_pressed("interact"):
				_try_interact()
			elif event.is_action_pressed("open_shop"):
				emit_signal("open_shop_requested")

	elif event is InputEventMouseMotion:
		if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
			var motion := event as InputEventMouseMotion
			_yaw_deg -= motion.relative.x * mouse_sensitivity
			_pitch_deg = clamp(
				_pitch_deg - motion.relative.y * mouse_sensitivity,
				min_pitch_deg,
				max_pitch_deg
			)
			_apply_camera_rotation()


func _update_mouse_mode() -> void:
	if _right_dragging or _left_dragging:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	else:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _apply_camera_rotation() -> void:
	camera_pivot.rotation_degrees = Vector3(_pitch_deg, _yaw_deg, 0.0)


func _process(_delta: float) -> void:
	_lock_skeleton_in_place()


func _lock_skeleton_in_place() -> void:
	if not _skeleton:
		return
	for idx: int in _root_bones:
		_skeleton.set_bone_pose_position(idx, _root_rest_positions[idx])


func _physics_process(delta: float) -> void:
	if _dead:
		return
	if not gameplay_active:
		_yaw_deg += delta * 8.0
		_apply_camera_rotation()
		return

	# Cooldowns & Combo decay
	_cd1 = maxf(0.0, _cd1 - delta)
	_cd2 = maxf(0.0, _cd2 - delta)
	_cd3 = maxf(0.0, _cd3 - delta)
	_cd4 = maxf(0.0, _cd4 - delta)
	_cd5 = maxf(0.0, _cd5 - delta)
	_basic_cd = maxf(0.0, _basic_cd - delta)
	_hurt_time = maxf(0.0, _hurt_time - delta)
	_attack_anim_time = maxf(0.0, _attack_anim_time - delta)
	_invuln_time = maxf(0.0, _invuln_time - delta)
	_update_lock_on(delta)
	if Input.get_connected_joypads().size() > 0:
		var rx := Input.get_joy_axis(0, JOY_AXIS_RIGHT_X)
		var ry := Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y)
		if absf(rx) > 0.18 or absf(ry) > 0.18:
			var look_spd := 165.0 * clampf(mouse_sensitivity / 0.25, 0.4, 2.5)
			_yaw_deg -= (rx if absf(rx) > 0.18 else 0.0) * look_spd * delta
			_pitch_deg = clamp(_pitch_deg - (ry if absf(ry) > 0.18 else 0.0) * look_spd * delta, min_pitch_deg, max_pitch_deg)
			_apply_camera_rotation()
		var rt_down := Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT) > 0.5
		if rt_down and not _rt_held:
			_rt_held = true
			_try_select_enemy_at_aim()
			_try_basic_cast()
		elif not rt_down:
			_rt_held = false
	if _combo > 0:
		_combo_timer -= delta
		if _combo_timer <= 0.0:
			_combo = 0
			emit_signal("combo_changed", 0)
	emit_signal("cooldowns_updated", _cd1, CD1_MAX, _cd2, CD2_MAX, _cd3, CD3_MAX, _cd4, CD4_MAX, _cd5, CD5_MAX)

	spring_arm.spring_length = lerp(spring_arm.spring_length, _target_zoom, clamp(zoom_smooth * delta, 0.0, 1.0))
	if _cam_shake > 0.0:
		_cam_shake = maxf(0.0, _cam_shake - delta * 4.5)
		camera.h_offset = randf_range(-_cam_shake, _cam_shake) * 0.12
		camera.v_offset = randf_range(-_cam_shake, _cam_shake) * 0.12
	else:
		camera.h_offset = 0.0
		camera.v_offset = 0.0

	if not is_on_floor():
		var grav_mult := fall_gravity_multiplier if velocity.y < 0.0 else gravity_multiplier
		velocity.y -= _gravity * grav_mult * delta
	else:
		if not _was_on_floor:
			_land_squash = 1.0
		if Input.is_action_just_pressed("jump") and _dodge_time <= 0.0:
			velocity.y = jump_velocity
			if sfx:
				sfx.play("jump", 0.06, -6.0)

	_was_on_floor = is_on_floor()

	var input_vec := Vector2.ZERO
	input_vec.x = Input.get_action_strength("move_right") - Input.get_action_strength("move_left")
	input_vec.y = Input.get_action_strength("move_backward") - Input.get_action_strength("move_forward")

	if _left_dragging and _right_dragging and input_vec.y == 0.0:
		input_vec.y = -1.0

	if input_vec.length() > 1.0:
		input_vec = input_vec.normalized()

	var cam_basis := Basis(Vector3.UP, deg_to_rad(_yaw_deg))
	var move_dir := (cam_basis * Vector3(input_vec.x, 0.0, input_vec.y)).normalized()

	var wants_sprint := (Input.is_action_pressed("sprint") or _run_toggled) and move_dir.length_squared() > 0.01
	var is_sprinting := wants_sprint and stamina > 2.0 and _dodge_time <= 0.0
	if is_sprinting:
		stamina = maxf(0.0, stamina - sprint_stamina_cost * delta)
	else:
		stamina = minf(max_stamina, stamina + stamina_regen * delta)
	_emit_stats()

	if _dodge_time > 0.0:
		_dodge_time = maxf(0.0, _dodge_time - delta)
		velocity.x = _dodge_dir.x * 15.0
		velocity.z = _dodge_dir.z * 15.0
	else:
		var target_speed := sprint_speed if is_sprinting else walk_speed
		var accel := acceleration if is_on_floor() else acceleration * air_control
		var decel := deceleration if is_on_floor() else deceleration * (air_control * 0.5)
		if move_dir.length_squared() > 0.001:
			velocity.x = move_toward(velocity.x, move_dir.x * target_speed, accel * delta)
			velocity.z = move_toward(velocity.z, move_dir.z * target_speed, accel * delta)
		else:
			velocity.x = move_toward(velocity.x, 0.0, decel * delta)
			velocity.z = move_toward(velocity.z, 0.0, decel * delta)

	_try_step_up(delta, move_dir)
	move_and_slide()

	if _spin_time > 0.0:
		_spin_time = maxf(0.0, _spin_time - delta)
		visual_pivot.rotation.y += delta * 22.0
	elif _dodge_time > 0.0:
		var target_yaw := atan2(_dodge_dir.x, _dodge_dir.z)
		visual_pivot.rotation.y = lerp_angle(visual_pivot.rotation.y, target_yaw, 20.0 * delta)
	elif is_instance_valid(_locked_target):
		var to_lock := _locked_target.global_position - global_position
		to_lock.y = 0.0
		if to_lock.length_squared() > 0.01:
			visual_pivot.rotation.y = lerp_angle(visual_pivot.rotation.y, atan2(to_lock.x, to_lock.z), rotation_speed * delta)
	elif move_dir.length_squared() > 0.001:
		var target_yaw := atan2(move_dir.x, move_dir.z)
		visual_pivot.rotation.y = lerp_angle(visual_pivot.rotation.y, target_yaw, rotation_speed * delta)

	_update_procedural_animation(delta, is_sprinting)
	_lock_skeleton_in_place()
	_animate_weapon(delta)
	_scan_interactables()


func _try_step_up(delta: float, move_dir: Vector3) -> void:
	if not is_on_floor() or move_dir.length_squared() < 0.001:
		return
	var horiz_motion := Vector3(velocity.x, 0.0, velocity.z) * delta
	if horiz_motion.length_squared() < 0.00001:
		horiz_motion = move_dir * 0.12
	if not test_move(global_transform, horiz_motion):
		return
	const MAX_STEP := 0.50
	var up_xform := global_transform
	up_xform.origin.y += MAX_STEP
	if test_move(up_xform, horiz_motion):
		return
	var ray_from := up_xform.origin + horiz_motion.normalized() * 0.25 + Vector3(0, 0.05, 0)
	var ray_to := ray_from - Vector3(0, MAX_STEP + 0.1, 0)
	var query := PhysicsRayQueryParameters3D.create(ray_from, ray_to, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit and hit.normal.y > 0.7:
		var step_h: float = hit.position.y - global_position.y
		if step_h > 0.02 and step_h <= MAX_STEP:
			global_position.y = hit.position.y + 0.01


func _animate_weapon(delta: float) -> void:
	if not _weapon_pivot:
		return
	if _spin_time > 0.0:
		_weapon_pivot.rotation_degrees = Vector3(0, 0, -90)
	elif _swing_time > 0.0:
		_swing_time = maxf(0.0, _swing_time - delta)
		var t := 1.0 - (_swing_time / 0.25)
		_weapon_pivot.rotation_degrees = Vector3(lerpf(-65, 95, t), lerpf(-25, 45, t), 0)
	else:
		_weapon_pivot.rotation_degrees = _weapon_pivot.rotation_degrees.lerp(Vector3.ZERO, 16.0 * delta)


func _update_procedural_animation(delta: float, is_sprinting: bool) -> void:
	var horiz_speed := Vector2(velocity.x, velocity.z).length()
	var moving := horiz_speed > 0.1 and is_on_floor()

	if _anim_player:
		rotation.x = 0.0
		rotation.z = 0.0
		visual_pivot.rotation.x = 0.0
		visual_pivot.rotation.z = 0.0
		model_node.position = Vector3(0.0, -0.95, 0.0)
		model_node.rotation.x = 0.0
		model_node.rotation.z = 0.0
		model_node.scale = Vector3.ONE * 1.9

		if _dodge_time > 0.0:
			var roll_t := 1.0 - (_dodge_time / 0.38)
			if _roll_pivot:
				_roll_pivot.rotation.x = roll_t * TAU
			_anim_player.speed_scale = 1.6
			_play_anim("run", 0.06)
			if dust_particles:
				dust_particles.emitting = true
			return

		if _roll_pivot:
			_roll_pivot.rotation.x = 0.0
		_anim_player.speed_scale = 1.0
		if _attack_anim_time > 0.0:
			_anim_player.speed_scale = 1.35
			_play_anim("slash", 0.05)
		elif _hurt_time > 0.0:
			_play_anim("hurt", 0.05)
		elif moving:
			var running := is_sprinting or horiz_speed > 4.8
			if running:
				_play_anim("run", 0.12)
			else:
				_play_anim("walk", 0.12)
			if dust_particles:
				dust_particles.emitting = running
		else:
			_play_anim("idle", 0.12)
			if dust_particles:
				dust_particles.emitting = false
		return

	var speed_ratio := clampf(horiz_speed / walk_speed, 0.0, 1.6)
	_land_squash = move_toward(_land_squash, 0.0, delta * 5.0)

	if moving:
		var freq := step_frequency * (1.55 if is_sprinting else 1.0)
		var amp := 1.75 if is_sprinting else 1.0
		_walk_phase += delta * freq

		var step_half := int(floor(_walk_phase / PI))
		if step_half != _last_step_half:
			_last_step_half = step_half
			if sfx:
				sfx.play("step", 0.14, -13.0)

		var bob := absf(sin(_walk_phase)) * step_bob_height * minf(speed_ratio, 1.35) * amp
		var sway_x := sin(_walk_phase) * step_sway_x * minf(speed_ratio, 1.2) * amp
		var roll_rad := deg_to_rad(sin(_walk_phase) * step_roll_deg * minf(speed_ratio, 1.3) * amp)
		var yaw_twist_rad := deg_to_rad(cos(_walk_phase) * step_yaw_deg * minf(speed_ratio, 1.2) * amp)
		var lean_deg := 20.0 if is_sprinting else forward_lean_deg
		var lean_rad := deg_to_rad(lean_deg * minf(speed_ratio, 1.4))

		model_node.position.y = lerp(model_node.position.y, bob, 18.0 * delta)
		model_node.position.x = lerp(model_node.position.x, sway_x, 18.0 * delta)
		model_node.rotation.z = lerp(model_node.rotation.z, roll_rad, 16.0 * delta)
		model_node.rotation.y = lerp(model_node.rotation.y, yaw_twist_rad, 16.0 * delta)
		model_node.rotation.x = lerp(model_node.rotation.x, lean_rad, 12.0 * delta)

		if dust_particles:
			dust_particles.emitting = true
	else:
		_idle_phase += delta * idle_breath_speed
		var breath := sin(_idle_phase) * idle_breath_amount
		model_node.position.y = lerp(model_node.position.y, breath, 10.0 * delta)
		model_node.position.x = lerp(model_node.position.x, 0.0, 12.0 * delta)
		model_node.rotation.z = lerp(model_node.rotation.z, 0.0, 12.0 * delta)
		model_node.rotation.y = lerp(model_node.rotation.y, 0.0, 12.0 * delta)
		model_node.rotation.x = lerp(model_node.rotation.x, 0.0, 12.0 * delta)

		if dust_particles:
			dust_particles.emitting = false

	var squash_y := 1.0 - _land_squash * 0.12
	var squash_xz := 1.0 + _land_squash * 0.08
	model_node.scale = model_node.scale.lerp(Vector3(squash_xz, squash_y, squash_xz), 18.0 * delta)


func _try_select_enemy_at_aim() -> void:
	var cam := get_viewport().get_camera_3d()
	if not cam:
		return
	var origin := cam.global_position
	var dir := -cam.global_transform.basis.z.normalized()
	var best: Node3D = null
	var best_score := 999.0
	for e: Node in get_tree().get_nodes_in_group("enemies"):
		if e is Node3D and float(e.get("hp")) > 0.0:
			var e3 := e as Node3D
			var to_e := (e3.global_position + Vector3(0, 1.1, 0)) - origin
			var dist := to_e.length()
			if dist > 26.0 or dist < 0.5:
				continue
			var proj := to_e.dot(dir)
			if proj <= 0.0:
				continue
			var perp := (to_e - dir * proj).length()
			if perp <= 2.4 and dist < best_score:
				best_score = dist
				best = e3
	if best:
		_locked_target = best
		if _lock_ring:
			_lock_ring.visible = true
			_lock_ring.global_position = best.global_position + Vector3(0, 0.15, 0)
		emit_signal("target_hit", best)


func _toggle_lock_on() -> void:
	if is_instance_valid(_locked_target):
		_locked_target = null
		_lock_ring.visible = false
		return
	var best: Node3D = null
	var best_dist := 18.0
	for e: Node in get_tree().get_nodes_in_group("enemies"):
		if e is Node3D and e.get("hp") > 0.0:
			var d := (e as Node3D).global_position.distance_to(global_position)
			if d < best_dist:
				best_dist = d
				best = e as Node3D
	_locked_target = best


func _update_lock_on(delta: float) -> void:
	if not is_instance_valid(_locked_target) or _locked_target.get("hp") <= 0.0 or _locked_target.global_position.distance_to(global_position) > 22.0:
		_locked_target = null
		if _lock_ring:
			_lock_ring.visible = false
		return
	if _lock_ring:
		_lock_ring.visible = true
		_lock_ring.global_position = _locked_target.global_position + Vector3(0, 0.15, 0)
		_lock_ring.rotation.y += delta * 2.5
	var to_t := _locked_target.global_position - global_position
	var desired_yaw := rad_to_deg(atan2(-to_t.x, -to_t.z))
	_yaw_deg = rad_to_deg(lerp_angle(deg_to_rad(_yaw_deg), deg_to_rad(desired_yaw), 6.0 * delta))
	_apply_camera_rotation()


func _try_basic_cast() -> void:
	if _basic_cd > 0.0:
		return
	_basic_cd = 0.34
	_basic_step = (_basic_step + 1) % 4
	_swing_time = 0.22
	_attack_anim_time = 0.42
	_current_anim = ""
	var is_finisher := _basic_step == 3
	if sfx:
		sfx.play("slash", 0.12, -3.5)

	var forward := visual_pivot.global_transform.basis.z.normalized()
	if is_instance_valid(_locked_target):
		var to_l := _locked_target.global_position - global_position
		to_l.y = 0.0
		if to_l.length_squared() > 0.01:
			forward = to_l.normalized()
	velocity += forward * (6.0 if is_finisher else 3.2)

	var hit_any := false
	for enemy: Node in get_tree().get_nodes_in_group("enemies"):
		if enemy is Node3D and enemy.has_method("take_damage"):
			var to_e: Vector3 = (enemy as Node3D).global_position - global_position
			to_e.y = 0.0
			if to_e.length() <= 2.8 and (to_e.length() < 0.8 or forward.dot(to_e.normalized()) > 0.05):
				var dmg := (18.0 + bonus_damage * 0.7) * (1.5 if is_finisher else 1.0)
				enemy.take_damage(dmg, global_position, is_finisher)
				emit_signal("target_hit", enemy as Node3D)
				hit_any = true
	if hit_any:
		_combo += 1
		_combo_timer = 4.0
		emit_signal("combo_changed", _combo)
		_cam_shake = 0.65 if is_finisher else 0.30
		if is_finisher:
			_trigger_hitstop(0.055)
		if sfx:
			sfx.play("crit" if is_finisher else "hit", 0.12, -2.0 if is_finisher else -2.5)


func _try_dodge() -> void:
	if _cd5 > 0.0 or stamina < 20.0 or _dodge_time > 0.0:
		return
	_cd5 = CD5_MAX
	stamina -= 20.0
	_dodge_time = 0.38
	_invuln_time = 0.45
	if sfx:
		sfx.play("dodge", 0.08, -3.0)

	var horiz := Vector3(velocity.x, 0.0, velocity.z)
	if horiz.length_squared() > 0.2:
		_dodge_dir = horiz.normalized()
	else:
		_dodge_dir = visual_pivot.global_transform.basis.z.normalized()


func _try_skill_cleave() -> void:
	if _cd1 > 0.0 or stamina < 12.0:
		return
	_cd1 = CD1_MAX
	stamina -= 12.0
	_swing_time = 0.25
	_attack_anim_time = 0.45
	_current_anim = ""
	if sfx:
		sfx.play("slash", 0.1, -3.0)

	var forward := visual_pivot.global_transform.basis.z.normalized()
	velocity += forward * 5.5
	_spawn_ring_vfx(global_position + forward * 1.1 + Vector3(0, 1.0, 0), 1.4, Color(1.0, 0.72, 0.25))

	var hit_any := false
	for enemy: Node in get_tree().get_nodes_in_group("enemies"):
		if enemy is Node3D and enemy.has_method("take_damage"):
			var to_e: Vector3 = (enemy as Node3D).global_position - global_position
			to_e.y = 0.0
			if to_e.length() <= 3.0 and (to_e.length() < 0.8 or forward.dot(to_e.normalized()) > 0.1):
				var is_crit := randf() < 0.22
				var dmg := (28.0 + bonus_damage) * (1.6 if is_crit else 1.0)
				enemy.take_damage(dmg, global_position, is_crit)
				emit_signal("target_hit", enemy as Node3D)
				hit_any = true
	if hit_any:
		_combo += 1
		_combo_timer = 4.0
		emit_signal("combo_changed", _combo)
		_cam_shake = 0.75
		_trigger_hitstop(0.05)
		if sfx:
			sfx.play("crit", 0.12, -2.0)


func _try_skill_whirlwind() -> void:
	if _cd2 > 0.0 or stamina < 26.0:
		return
	_cd2 = CD2_MAX
	stamina -= 26.0
	_spin_time = 0.35
	_attack_anim_time = 0.45
	_current_anim = ""
	if sfx:
		sfx.play("slash", 0.08, -1.0)
	_spawn_ring_vfx(global_position + Vector3(0, 0.9, 0), 3.4, Color(0.95, 0.32, 0.18))

	var hit_any := false
	for enemy: Node in get_tree().get_nodes_in_group("enemies"):
		if enemy is Node3D and enemy.has_method("take_damage"):
			if (enemy as Node3D).global_position.distance_to(global_position) <= 3.7:
				var is_crit := randf() < 0.22
				var dmg := (42.0 + bonus_damage * 1.2) * (1.5 if is_crit else 1.0)
				enemy.take_damage(dmg, global_position, is_crit)
				emit_signal("target_hit", enemy as Node3D)
				hit_any = true
	if hit_any:
		_combo += 1
		_combo_timer = 4.0
		emit_signal("combo_changed", _combo)
		_cam_shake = 1.05
		_trigger_hitstop(0.06)
		if sfx:
			sfx.play("crit", 0.1, -1.0)


func _try_skill_heal() -> void:
	if _cd3 > 0.0 or stamina < 22.0 or hp >= max_hp:
		return
	_cd3 = CD3_MAX
	stamina -= 22.0
	hp = minf(max_hp, hp + 35.0)
	if sfx:
		sfx.play("heal", 0.04, -3.0)
	_spawn_ring_vfx(global_position + Vector3(0, 0.6, 0), 1.6, Color(0.35, 1.0, 0.45))
	_emit_stats()


func _spawn_ring_vfx(pos: Vector3, max_radius: float, col: Color) -> void:
	var mesh_inst := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.35
	torus.outer_radius = 0.55
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = col
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	torus.material = mat
	mesh_inst.mesh = torus
	get_parent().add_child(mesh_inst)
	mesh_inst.global_position = pos

	var tw := create_tween()
	tw.tween_property(mesh_inst, "scale", Vector3(max_radius, 0.5, max_radius), 0.24)
	tw.parallel().tween_property(mat, "albedo_color:a", 0.0, 0.24)
	tw.tween_callback(mesh_inst.queue_free)


func _scan_interactables() -> void:
	var best: Node = null
	var best_dist := 3.2
	for item: Node in get_tree().get_nodes_in_group("interactables"):
		if item is Node3D and item.has_method("get_prompt"):
			var d := (item as Node3D).global_position.distance_to(global_position)
			if d < best_dist:
				best_dist = d
				best = item
	_nearest_interactable = best
	if best:
		emit_signal("interact_prompt_changed", best.get_prompt(self))
	else:
		emit_signal("interact_prompt_changed", "")


func _try_interact() -> void:
	if is_instance_valid(_nearest_interactable) and _nearest_interactable.has_method("interact"):
		_nearest_interactable.interact(self)


func add_camera_shake(amount: float) -> void:
	_cam_shake = maxf(_cam_shake, amount)


func _trigger_hitstop(duration: float = 0.045) -> void:
	Engine.time_scale = 0.08
	var t := get_tree().create_timer(duration, true, false, true)
	t.timeout.connect(func() -> void:
		Engine.time_scale = 1.0
	)


func take_damage(amount: float, from_pos: Vector3) -> void:
	if _dead or _invuln_time > 0.0:
		return
	hp = maxf(0.0, hp - amount)
	_hurt_time = 0.28
	_cam_shake = 0.9
	if sfx:
		sfx.play("hurt", 0.1, -2.0)

	var kb := global_position - from_pos
	kb.y = 0.0
	if kb.length_squared() > 0.001:
		kb = kb.normalized() * 5.0
		velocity.x += kb.x
		velocity.z += kb.z

	_emit_stats()
	if hp <= 0.0:
		_dead = true
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		_current_anim = ""
		_play_anim("fall", 0.08)
		emit_signal("player_died")


func _play_death_fall_model() -> void:
	var fall_path := "res://assets/models/goblin_fall.glb"
	if not ResourceLoader.exists(fall_path):
		return
	var packed := load(fall_path) as PackedScene
	if not packed:
		return
	model_node.visible = false
	var inst := packed.instantiate()
	inst.name = "FallModel"
	inst.scale = Vector3.ONE * 1.9
	visual_pivot.add_child(inst)
	var ap := _find_anim_player(inst)
	if ap and ap.has_animation("fall"):
		ap.play("fall")


func _find_anim_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for c: Node in node.get_children():
		var found := _find_anim_player(c)
		if found:
			return found
	return null


func add_reward(gold_amt: int, heal_amt: float = 0.0, give_key: bool = false) -> void:
	gold += gold_amt
	if heal_amt > 0.0:
		hp = minf(max_hp, hp + heal_amt)
	if give_key:
		has_keep_key = true
	if sfx:
		sfx.play("pickup", 0.06, -3.0)
	_emit_stats()


func buy_upgrade(cost: int, kind: String) -> bool:
	if gold < cost:
		return false
	match kind:
		"damage":
			if shop_dmg_lv >= MAX_SHOP_LV:
				return false
			shop_dmg_lv += 1
			bonus_damage += 8.0
		"armor":
			if shop_armor_lv >= MAX_SHOP_LV:
				return false
			shop_armor_lv += 1
			max_hp += 30.0
			hp = max_hp
		"stamina":
			if shop_stamina_lv >= MAX_SHOP_LV:
				return false
			shop_stamina_lv += 1
			max_stamina += 30.0
			stamina_regen += 6.0
			stamina = max_stamina
		_:
			return false
	gold -= cost
	if sfx:
		sfx.play("pickup", 0.05, -2.0)
	_emit_stats()
	return true


func respawn() -> void:
	_dead = false
	_current_anim = ""
	_play_anim("idle", 0.0)
	hp = max_hp
	stamina = max_stamina
	velocity = Vector3.ZERO
	global_position = _spawn_pos
	_emit_stats()


func get_xp_for_next_level() -> int:
	if level >= MAX_LEVEL:
		return 0
	return 120 + (level - 1) * 80 + (level - 1) * (level - 1) * 15


func add_xp(amount: int) -> void:
	if amount <= 0 or level >= MAX_LEVEL:
		emit_signal("xp_changed", 0, 0, level)
		return
	xp += amount
	var leveled := false
	while level < MAX_LEVEL and xp >= get_xp_for_next_level():
		xp -= get_xp_for_next_level()
		level += 1
		max_hp += 10.0
		hp = max_hp
		max_stamina += 6.0
		stamina = max_stamina
		bonus_damage += 2.5
		leveled = true
		emit_signal("level_up", level)
	if level >= MAX_LEVEL:
		xp = 0
	if leveled and sfx:
		sfx.play("heal", 0.05, -1.5)
	_emit_stats()


func _emit_stats() -> void:
	emit_signal("stats_changed", hp, max_hp, stamina, max_stamina, gold, has_keep_key)
	emit_signal("xp_changed", xp, get_xp_for_next_level(), level)
