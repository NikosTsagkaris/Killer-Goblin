extends Node3D
class_name ChestInteractable

## Interactive wooden/iron treasure chest with proximity [E] prompt and golden burst.

signal chest_opened(gold_reward: int)

@export var gold_reward: int = 12
@export var heal_reward: float = 15.0

var opened: bool = false
var _lid: Node3D


func _ready() -> void:
	add_to_group("interactables")
	_build_visual()


# Spawn 3D chest mesh (F16 iron-bound -> Dungeon gold -> procedural fallback) and collision
func _build_visual() -> void:
	var f16_body := "res://assets/models/f16/glb/SM_F16_Chest_Iron_Bound_Body.glb"
	var f16_lid := "res://assets/models/f16/glb/SM_F16_Chest_Iron_Bound_Lid.glb"
	if ResourceLoader.exists(f16_body) and ResourceLoader.exists(f16_lid):
		var b_inst := (load(f16_body) as PackedScene).instantiate()
		add_child(b_inst)
		_lid = Node3D.new()
		_lid.position = Vector3(0, 0.40, -0.25)
		add_child(_lid)
		var l_inst := (load(f16_lid) as PackedScene).instantiate()
		l_inst.position = Vector3(0, -0.40, 0.25)
		_lid.add_child(l_inst)
		var sb_f := StaticBody3D.new()
		var cs_f := CollisionShape3D.new()
		var box_f := BoxShape3D.new(); box_f.size = Vector3(1.0, 0.75, 0.65)
		cs_f.shape = box_f; cs_f.position = Vector3(0, 0.375, 0)
		sb_f.add_child(cs_f); add_child(sb_f)
		return

	var glb := "res://assets/models/dungeon/Chest_Gold.glb"
	if ResourceLoader.exists(glb):
		var packed := load(glb) as PackedScene
		if packed:
			var inst := packed.instantiate()
			inst.scale = Vector3.ONE * 1.15
			add_child(inst)
			_lid = inst
			var sb_g := StaticBody3D.new()
			var cs_g := CollisionShape3D.new()
			var box_g := BoxShape3D.new(); box_g.size = Vector3(1.1, 0.75, 0.72)
			cs_g.shape = box_g; cs_g.position = Vector3(0, 0.375, 0)
			sb_g.add_child(cs_g); add_child(sb_g)
			return
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.24, 0.14, 0.07); wood.roughness = 0.85
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.75, 0.58, 0.18); iron.metallic = 0.85; iron.roughness = 0.35

	var base := MeshInstance3D.new()
	var bm := BoxMesh.new(); bm.size = Vector3(1.1, 0.55, 0.72); bm.material = wood
	base.mesh = bm; base.position = Vector3(0, 0.275, 0)
	add_child(base)

	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new(); box.size = Vector3(1.1, 0.75, 0.72)
	cs.shape = box; cs.position = Vector3(0, 0.375, 0)
	sb.add_child(cs); add_child(sb)

	_lid = Node3D.new(); _lid.position = Vector3(0, 0.55, -0.36); add_child(_lid)
	var lid_m := MeshInstance3D.new()
	var lm := BoxMesh.new(); lm.size = Vector3(1.14, 0.22, 0.74); lm.material = wood
	lid_m.mesh = lm; lid_m.position = Vector3(0, 0.11, 0.36)
	_lid.add_child(lid_m)

	var lock := MeshInstance3D.new()
	var lkm := BoxMesh.new(); lkm.size = Vector3(0.20, 0.24, 0.08); lkm.material = iron
	lock.mesh = lkm; lock.position = Vector3(0, 0.45, 0.38)
	add_child(lock)


# Return [E] prompt while closed; hide once looted
func get_prompt(_player: Node) -> String:
	return "" if opened else "[E] Open Treasure Chest"


# Open lid, award gold/HP/XP, spawn 3D drop popup and HUD toast
func interact(player: Node) -> void:
	if opened:
		return
	opened = true
	var tw := create_tween()
	tw.tween_property(_lid, "rotation:x", deg_to_rad(-88.0), 0.35)
	_spawn_golden_burst()
	if player and player.has_method("add_reward"):
		player.add_reward(gold_reward, heal_reward, false)
	if player and player.has_method("add_xp"):
		player.add_xp(15)
	_spawn_drop_label()
	if player and player.get_parent():
		var hud := player.get_parent().get_node_or_null("HUD")
		if hud and hud.has_method("show_loot_toast"):
			hud.show_loot_toast("Chest Loot: +%d Gold, +%d HP, +15 XP" % [gold_reward, int(heal_reward)])
	emit_signal("chest_opened", gold_reward)


# Rising 3D label above the chest showing exact loot dropped
func _spawn_drop_label() -> void:
	var lbl := Label3D.new()
	lbl.text = "+%d Gold\n+%d HP  +15 XP" % [gold_reward, int(heal_reward)]
	lbl.font_size = 38
	lbl.modulate = Color(1.0, 0.86, 0.24)
	lbl.outline_modulate = Color(0.05, 0.04, 0.02)
	lbl.outline_size = 8
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.position = Vector3(0, 1.05, 0)
	add_child(lbl)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(lbl, "position:y", 2.45, 1.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "modulate:a", 0.0, 1.6).set_delay(0.35)
	tw.chain().tween_callback(lbl.queue_free)


func _spawn_golden_burst() -> void:
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.80, 0.25); light.light_energy = 4.0; light.omni_range = 6.0
	light.position = Vector3(0, 0.9, 0)
	add_child(light)

	var gp := GPUParticles3D.new()
	gp.one_shot = true; gp.explosiveness = 0.9; gp.amount = 24; gp.lifetime = 0.9
	gp.position = Vector3(0, 0.7, 0)
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0); pm.spread = 55.0
	pm.initial_velocity_min = 2.0; pm.initial_velocity_max = 4.5
	gp.process_material = pm
	var sm := SphereMesh.new(); sm.radius = 0.06; sm.height = 0.12
	var mat := StandardMaterial3D.new(); mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.85, 0.25)
	sm.material = mat; gp.draw_pass_1 = sm
	add_child(gp)
	gp.emitting = true

	var tw := create_tween()
	tw.tween_property(light, "light_energy", 0.0, 1.2)
	tw.tween_callback(light.queue_free)
