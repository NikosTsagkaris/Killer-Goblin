extends EnemyAI
class_name BossController

## Citadel Boss with dramatic HUD Boss Bar and 3 distinct attacks:
## 1) Heavy Cleave, 2) Dash Slam, 3) Summon Minions at 50% HP.

var boss_title: String = "Dread Lord Malakor, Warden of the High Castle"
var minion_scene: PackedScene

var _boss_hud: CanvasLayer
var _boss_bar: ProgressBar
var _boss_panel: PanelContainer
var _summoned_half_hp: bool = false
var _dash_time: float = 0.0
var _dash_dir: Vector3 = Vector3.ZERO
var _attack_index: int = 0


func _ready() -> void:
	enemy_name = boss_title
	max_hp = 450.0
	attack_damage = 26.0
	aggro_radius = 24.0
	attack_range = 3.0
	chase_speed = 5.2
	gold_reward = 300
	super._ready()
	_visual.scale = Vector3.ONE * 1.45
	_hp_bar_root.visible = false
	_build_boss_hud()


func _build_boss_hud() -> void:
	_boss_hud = CanvasLayer.new()
	add_child(_boss_hud)

	_boss_panel = PanelContainer.new()
	_boss_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_boss_panel.offset_left = -260; _boss_panel.offset_top = 86
	_boss_panel.offset_right = 260; _boss_panel.offset_bottom = 142
	_boss_panel.visible = false
	_boss_hud.add_child(_boss_panel)

	var vbox := VBoxContainer.new()
	_boss_panel.add_child(vbox)

	var lbl := Label.new()
	lbl.text = boss_title
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.modulate = Color(1.0, 0.78, 0.30)
	vbox.add_child(lbl)

	_boss_bar = ProgressBar.new()
	_boss_bar.custom_minimum_size = Vector2(500, 22)
	_boss_bar.max_value = max_hp
	_boss_bar.value = hp
	_boss_bar.show_percentage = false
	var sb := StyleBoxFlat.new(); sb.bg_color = Color(0.75, 0.10, 0.12)
	_boss_bar.add_theme_stylebox_override("fill", sb)
	vbox.add_child(_boss_bar)


func _physics_process(delta: float) -> void:
	if _state == State.DEAD:
		_boss_panel.visible = false
		return

	if _dash_time > 0.0:
		_dash_time -= delta
		velocity.x = _dash_dir.x * 16.0
		velocity.z = _dash_dir.z * 16.0
		move_and_slide()
		if _dash_time <= 0.0:
			_do_slam_aoe()
		return

	super._physics_process(delta)

	var show_bar := false
	for p: Node in get_tree().get_nodes_in_group("player"):
		if p is Node3D and (p as Node3D).global_position.distance_to(global_position) <= 28.0:
			show_bar = true
			break
	_boss_panel.visible = show_bar
	_boss_bar.max_value = max_hp
	_boss_bar.value = hp


func _execute_attack() -> void:
	if _state == State.DEAD or not is_instance_valid(_player):
		return
	_attack_index = (_attack_index + 1) % 3
	if _attack_index == 1:
		# Dash Slam
		var d := _player.global_position - global_position; d.y = 0.0
		_dash_dir = d.normalized() if d.length_squared() > 0.01 else Vector3.FORWARD
		_dash_time = 0.32
	else:
		# Heavy Cleave
		if global_position.distance_to(_player.global_position) <= attack_range + 1.2:
			if _player.has_method("take_damage"):
				_player.take_damage(attack_damage * 1.15, global_position)


func _do_slam_aoe() -> void:
	if is_instance_valid(_player) and global_position.distance_to(_player.global_position) <= 4.2:
		if _player.has_method("take_damage"):
			_player.take_damage(attack_damage * 1.3, global_position)


func take_damage(amount: float, from_pos: Vector3, is_crit: bool = false) -> void:
	super.take_damage(amount, from_pos, is_crit)
	if not _summoned_half_hp and hp > 0.0 and hp <= max_hp * 0.5:
		_summoned_half_hp = true
		_summon_minions()


func _summon_minions() -> void:
	for sx: float in [-4.0, 4.0]:
		var m := EnemyAI.new()
		m.enemy_name = "Citadel Guard"
		m.custom_model_scene = minion_scene
		m.max_hp = 65.0
		m.position = global_position + Vector3(sx, 0.2, 2.5)
		get_parent().add_child(m)
