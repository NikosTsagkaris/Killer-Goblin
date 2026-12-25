extends Node3D
class_name InteractableObject

signal interacted(obj: InteractableObject, player: Node)

@export var kind: String = "chest" # "chest", "keep_door", "dungeon_door", "dungeon_exit", "throne_exit", "merchant", "npc", "relic", "skull"
@export var npc_name: String = "Goblin Scholar"
@export var npc_id: String = ""
@export var gold_amount: int = 10
@export var heal_amount: float = 15.0

var opened: bool = false
var _lid: Node3D = null
var _door_l: Node3D = null
var _door_r: Node3D = null
var _door_col_l: CSGBox3D = null
var _door_col_r: CSGBox3D = null
var _quest_mark: Label3D = null
var _mark_t: float = 0.0


# Bob floating quest mark above NPC head
func _process(delta: float) -> void:
	if _quest_mark and _quest_mark.visible:
		_mark_t += delta
		_quest_mark.position.y = 2.65 + sin(_mark_t * 3.0) * 0.10


# Update overhead quest indicator: "!" pending, "?" active, hidden when done
func set_quest_mark(state: String) -> void:
	if not _quest_mark:
		return
	if state == "pending":
		_quest_mark.text = "!"
		_quest_mark.modulate = Color(1.0, 0.84, 0.14)
		_quest_mark.visible = true
	elif state == "active":
		_quest_mark.text = "?"
		_quest_mark.modulate = Color(0.75, 0.85, 1.0)
		_quest_mark.visible = true
	else:
		_quest_mark.visible = false


func _ready() -> void:
	add_to_group("interactables")
	if kind == "chest":
		_build_chest_visual()
	elif kind == "keep_door" or kind == "dungeon_door":
		_build_swinging_gate()
	elif kind == "throne_exit" or kind == "dungeon_exit":
		_build_door_marker()
	elif kind == "merchant":
		_build_merchant_npc()
	elif kind == "npc":
		_build_friendly_npc()
	elif kind == "relic":
		_build_relic_visual()
	elif kind == "skull":
		_build_skull_visual()


# Return context-sensitive [E] prompt based on interactable kind and key state
func get_prompt(player: Node) -> String:
	if opened and (kind == "chest" or kind == "relic" or kind == "skull" or kind == "keep_door" or kind == "dungeon_door"):
		return ""
	if kind == "chest":
		return "[E] Open Treasure Chest"
	elif kind == "relic":
		return "[E] Collect Arcane Moonstone"
	elif kind == "skull":
		return "[E] Collect Cursed Skull"
	elif kind == "npc":
		return "[E] Talk to %s" % npc_name
	elif kind == "keep_door":
		if player.get("has_keep_key"):
			return "[E] Open the Grand Keep Gates"
		return "[Locked] Defeat the Keep Warden for the Key"
	elif kind == "dungeon_door":
		if player.get("has_throne_key"):
			return "[E] Open the Throne Room Gates"
		return "[Locked] Defeat the Dungeon Jailer for the Key"
	elif kind == "throne_exit":
		return "[E] Return to Underkeep Dungeon"
	elif kind == "merchant":
		return "[E] Talk to Goblin Merchant (Shop)"
	return "[E] Interact"


# Handle [E] interaction for chests, relics, doors, merchants, and quest NPCs
func interact(player: Node) -> void:
	if opened and (kind == "chest" or kind == "relic" or kind == "skull"):
		return
	if kind == "chest":
		opened = true
		if _lid:
			var tw := create_tween()
			tw.tween_property(_lid, "rotation:x", deg_to_rad(-85.0), 0.35)
		if player.has_method("add_reward"):
			player.add_reward(gold_amount, heal_amount, false)
		emit_signal("interacted", self, player)
	elif kind == "relic" or kind == "skull":
		opened = true
		visible = false
		if player.get("sfx"):
			player.get("sfx").play("pickup", 0.08, -2.0)
		emit_signal("interacted", self, player)
	elif kind == "keep_door":
		if not opened and player.get("has_keep_key"):
			_swing_open_gate(player)
			emit_signal("interacted", self, player)
	elif kind == "dungeon_door":
		if not opened and player.get("has_throne_key"):
			_swing_open_gate(player)
			emit_signal("interacted", self, player)
	elif kind == "throne_exit" or kind == "dungeon_exit" or kind == "merchant" or kind == "npc":
		emit_signal("interacted", self, player)


func _swing_open_gate(player: Node) -> void:
	opened = true
	if player.get("sfx"):
		player.get("sfx").play("door", 0.04, -1.0)
	if _door_col_l:
		_door_col_l.use_collision = false
	if _door_col_r:
		_door_col_r.use_collision = false
	var tw := create_tween()
	if _door_l:
		tw.tween_property(_door_l, "rotation:y", deg_to_rad(-95.0), 0.75)
	if _door_r:
		tw.parallel().tween_property(_door_r, "rotation:y", deg_to_rad(95.0), 0.75)


func _build_swinging_gate() -> void:
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.20, 0.12, 0.07); wood.roughness = 0.88
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.22, 0.23, 0.25); iron.metallic = 0.88; iron.roughness = 0.4

	_door_l = Node3D.new(); _door_l.position = Vector3(-1.8, 0, 0); add_child(_door_l)
	_door_col_l = CSGBox3D.new(); _door_col_l.size = Vector3(1.8, 4.8, 0.35); _door_col_l.position = Vector3(0.9, 2.4, 0)
	_door_col_l.material = wood; _door_col_l.use_collision = true; _door_l.add_child(_door_col_l)
	var band_l := CSGBox3D.new(); band_l.size = Vector3(1.82, 0.22, 0.42); band_l.position = Vector3(0.9, 2.4, 0); band_l.material = iron
	_door_l.add_child(band_l)

	_door_r = Node3D.new(); _door_r.position = Vector3(1.8, 0, 0); add_child(_door_r)
	_door_col_r = CSGBox3D.new(); _door_col_r.size = Vector3(1.8, 4.8, 0.35); _door_col_r.position = Vector3(-0.9, 2.4, 0)
	_door_col_r.material = wood; _door_col_r.use_collision = true; _door_r.add_child(_door_col_r)
	var band_r := CSGBox3D.new(); band_r.size = Vector3(1.82, 0.22, 0.42); band_r.position = Vector3(-0.9, 2.4, 0); band_r.material = iron
	_door_r.add_child(band_r)


func _build_chest_visual() -> void:
	var glb := "res://assets/models/dungeon/Chest_Gold.glb"
	if ResourceLoader.exists(glb):
		var packed := load(glb) as PackedScene
		if packed:
			var inst := packed.instantiate()
			inst.scale = Vector3.ONE * 1.15
			add_child(inst)
			return
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.28, 0.16, 0.08)
	wood.roughness = 0.85

	var gold_mat := StandardMaterial3D.new()
	gold_mat.albedo_color = Color(0.82, 0.65, 0.20)
	gold_mat.metallic = 0.85
	gold_mat.roughness = 0.35

	var base := CSGBox3D.new()
	base.size = Vector3(1.1, 0.55, 0.72)
	base.position = Vector3(0, 0.275, 0)
	base.material = wood
	base.use_collision = true
	add_child(base)

	var lock := CSGBox3D.new()
	lock.size = Vector3(0.18, 0.22, 0.08)
	lock.position = Vector3(0, 0.45, 0.37)
	lock.material = gold_mat
	add_child(lock)

	_lid = Node3D.new()
	_lid.position = Vector3(0, 0.55, -0.36)
	add_child(_lid)

	var lid_mesh := CSGBox3D.new()
	lid_mesh.size = Vector3(1.12, 0.24, 0.74)
	lid_mesh.position = Vector3(0, 0.12, 0.36)
	lid_mesh.material = wood
	_lid.add_child(lid_mesh)


func _build_door_marker() -> void:
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(0.95, 0.72, 0.22)
	glow.emission_enabled = true
	glow.emission = Color(0.95, 0.65, 0.15)
	glow.emission_energy_multiplier = 2.5

	var orb := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.22
	sph.height = 0.44
	orb.mesh = sph
	orb.material_override = glow
	orb.position = Vector3(0, 1.4, 0)
	add_child(orb)


func _build_merchant_npc() -> void:
	_spawn_idle_goblin(1.80)

	# Merchant wooden backpack
	var pack_mat := StandardMaterial3D.new()
	pack_mat.albedo_color = Color(0.24, 0.14, 0.08)
	pack_mat.roughness = 0.9
	var pack := CSGBox3D.new()
	pack.size = Vector3(0.45, 0.55, 0.28)
	pack.position = Vector3(0, 1.05, -0.26)
	pack.material = pack_mat
	add_child(pack)
	_add_nameplate("Quartermaster Grizzle", Color(0.95, 0.82, 0.35))


func _build_friendly_npc() -> void:
	_spawn_idle_goblin(1.85)
	_add_nameplate(npc_name, Color(0.45, 0.88, 1.0))
	_quest_mark = Label3D.new()
	_quest_mark.text = "!"
	_quest_mark.font_size = 76
	_quest_mark.modulate = Color(1.0, 0.84, 0.14)
	_quest_mark.outline_modulate = Color(0.06, 0.04, 0.02)
	_quest_mark.outline_size = 10
	_quest_mark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_quest_mark.no_depth_test = true
	_quest_mark.position = Vector3(0, 2.65, 0)
	_quest_mark.visible = (npc_id != "")
	add_child(_quest_mark)


func _spawn_idle_goblin(sc: float) -> void:
	var path := "res://assets/models/goblin_idle.glb"
	if not ResourceLoader.exists(path):
		return
	var packed := load(path) as PackedScene
	if not packed:
		return
	var inst := packed.instantiate()
	inst.scale = Vector3.ONE * sc
	inst.rotation_degrees.y = -90.0
	add_child(inst)
	var ap := _find_ap(inst)
	if ap and ap.has_animation("idle"):
		ap.get_animation("idle").loop_mode = Animation.LOOP_LINEAR
		ap.play("idle")
		ap.seek(randf() * 1.5, true)


func _find_ap(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for c: Node in node.get_children():
		var found := _find_ap(c)
		if found:
			return found
	return null


func _build_relic_visual() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.28, 0.85, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(0.25, 0.80, 1.0)
	mat.emission_energy_multiplier = 4.0

	var crystal := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(0.38, 0.65, 0.38)
	pm.material = mat
	crystal.mesh = pm
	crystal.position = Vector3(0, 0.85, 0)
	add_child(crystal)

	var light := OmniLight3D.new()
	light.light_color = Color(0.3, 0.85, 1.0)
	light.light_energy = 2.2
	light.omni_range = 6.0
	light.position = Vector3(0, 0.9, 0)
	add_child(light)


func _build_skull_visual() -> void:
	var glb := "res://assets/models/dungeon/Skull.glb"
	if ResourceLoader.exists(glb):
		var packed := load(glb) as PackedScene
		if packed:
			var inst := packed.instantiate()
			inst.scale = Vector3.ONE * 1.4
			inst.position = Vector3(0, 0.5, 0)
			add_child(inst)
	var light := OmniLight3D.new()
	light.light_color = Color(0.85, 0.15, 0.95)
	light.light_energy = 2.0
	light.omni_range = 5.5
	light.position = Vector3(0, 0.8, 0)
	add_child(light)


func _add_nameplate(txt: String, col: Color) -> void:
	var lbl := Label3D.new()
	lbl.text = txt
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.font_size = 36
	lbl.modulate = col
	lbl.outline_modulate = Color(0.04, 0.04, 0.04)
	lbl.outline_size = 6
	lbl.position = Vector3(0, 2.25, 0)
	add_child(lbl)
