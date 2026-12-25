@tool
extends Node
class_name ProceduralBuildingFactory

## Builds realistic dark-fantasy PBR 3D structures, organic foliage, and craggy rocks
## using procedural FastNoiseLite normal maps and vertex displacement, with optional .glb overrides.

@export_group("Modular .GLB Overrides (Optional)")
@export var castle_keep_scene: PackedScene
@export var castle_wall_scene: PackedScene
@export var castle_tower_scene: PackedScene
@export var village_house_scene: PackedScene
@export var goblin_tent_scene: PackedScene
@export var pine_tree_scene: PackedScene
@export var rock_boulder_scene: PackedScene

var _stone_mat: StandardMaterial3D
var _dark_stone_mat: StandardMaterial3D
var _plaster_mat: StandardMaterial3D
var _wood_mat: StandardMaterial3D
var _roof_mat: StandardMaterial3D
var _window_mat: StandardMaterial3D
var _tent_mat: StandardMaterial3D
var _fire_mat: StandardMaterial3D
var _gold_mat: StandardMaterial3D
var _leaf_mat: StandardMaterial3D
var _rock_mat: StandardMaterial3D
var _scene_cache: Dictionary = {}
var _palisade_meshes: Array[CylinderMesh] = []


func ensure_materials() -> void:
	if _stone_mat:
		return
	var stone_alb := _noise_tex(256, FastNoiseLite.TYPE_CELLULAR, 0.06, 3, Color(0.22, 0.21, 0.20), Color(0.36, 0.34, 0.32), false)
	var stone_nrm := _noise_tex(256, FastNoiseLite.TYPE_CELLULAR, 0.06, 3, Color.BLACK, Color.WHITE, true)
	var grit_alb := _noise_tex(256, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.08, 4, Color(0.14, 0.14, 0.15), Color(0.25, 0.24, 0.23), false)
	var grit_nrm := _noise_tex(256, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.08, 4, Color.BLACK, Color.WHITE, true)
	var wood_alb := _noise_tex(128, FastNoiseLite.TYPE_PERLIN, 0.14, 3, Color(0.12, 0.07, 0.04), Color(0.24, 0.15, 0.08), false)
	var wood_nrm := _noise_tex(128, FastNoiseLite.TYPE_PERLIN, 0.14, 3, Color.BLACK, Color.WHITE, true)

	_stone_mat = _pbr_mat(stone_alb, stone_nrm, 0.90, 0.04, 2.8, Vector3(0.35, 0.35, 0.35))
	_dark_stone_mat = _pbr_mat(grit_alb, grit_nrm, 0.94, 0.06, 2.4, Vector3(0.4, 0.4, 0.4))
	_rock_mat = _pbr_mat(grit_alb, grit_nrm, 0.88, 0.04, 3.2, Vector3(0.5, 0.5, 0.5))
	_wood_mat = _pbr_mat(wood_alb, wood_nrm, 0.85, 0.04, 2.0, Vector3(0.8, 0.8, 0.8))

	_plaster_mat = _pbr_mat(grit_alb, grit_nrm, 0.94, 0.0, 1.4, Vector3(0.6, 0.6, 0.6))
	_plaster_mat.albedo_color = Color(0.56, 0.51, 0.44)

	_roof_mat = _pbr_mat(stone_alb, stone_nrm, 0.84, 0.06, 2.6, Vector3(0.8, 0.8, 0.8))
	_roof_mat.albedo_color = Color(0.24, 0.19, 0.17)

	_tent_mat = _pbr_mat(grit_alb, grit_nrm, 0.92, 0.0, 1.8, Vector3(0.8, 0.8, 0.8))
	_tent_mat.albedo_color = Color(0.45, 0.32, 0.20)

	_leaf_mat = _pbr_mat(grit_alb, grit_nrm, 0.94, 0.0, 1.4, Vector3(0.6, 0.6, 0.6))
	_leaf_mat.albedo_color = Color(0.18, 0.32, 0.16)

	_gold_mat = StandardMaterial3D.new()
	_gold_mat.albedo_color = Color(0.78, 0.60, 0.18)
	_gold_mat.metallic = 0.88; _gold_mat.roughness = 0.32

	_window_mat = StandardMaterial3D.new()
	_window_mat.albedo_color = Color(1.0, 0.74, 0.32)
	_window_mat.emission_enabled = true
	_window_mat.emission = Color(1.0, 0.62, 0.18)
	_window_mat.emission_energy_multiplier = 2.8

	_fire_mat = StandardMaterial3D.new()
	_fire_mat.albedo_color = Color(1.0, 0.52, 0.12)
	_fire_mat.emission_enabled = true
	_fire_mat.emission = Color(1.0, 0.45, 0.08)
	_fire_mat.emission_energy_multiplier = 4.5


func _noise_tex(sz: int, ntype: FastNoiseLite.NoiseType, freq: float, oct: int, ca: Color, cb: Color, as_nrm: bool) -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.noise_type = ntype; n.frequency = freq; n.fractal_octaves = oct
	if ntype == FastNoiseLite.TYPE_CELLULAR:
		n.cellular_distance_function = FastNoiseLite.DISTANCE_MANHATTAN
		n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	var t := NoiseTexture2D.new()
	t.width = sz; t.height = sz; t.seamless = true; t.noise = n
	if as_nrm:
		t.as_normal_map = true; t.bump_strength = 6.0
	else:
		var g := Gradient.new()
		g.set_color(0, ca); g.set_color(1, cb)
		t.color_ramp = g
	return t


func _pbr_mat(alb: Texture2D, nrm: Texture2D, rough: float, metal: float, n_scale: float, uv_sc: Vector3) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = alb
	m.normal_enabled = true; m.normal_texture = nrm; m.normal_scale = n_scale
	m.roughness = rough; m.metallic = metal
	m.uv1_triplanar = true; m.uv1_world_triplanar = true; m.uv1_scale = uv_sc
	return m


func create_village_house(pos: Vector3, rot_y: float) -> Node3D:
	ensure_materials()
	if village_house_scene:
		var inst := village_house_scene.instantiate() as Node3D
		inst.position = pos; inst.rotation.y = rot_y
		return inst

	var root := Node3D.new()
	root.position = pos; root.rotation.y = rot_y

	# Weathered stone foundation + timber-framed cottage + stone chimney + pitched shingle roof
	_add_solid_box(root, Vector3(6.4, 0.7, 5.4), Vector3(0, 0.35, 0), _dark_stone_mat)
	_add_solid_box(root, Vector3(5.8, 3.0, 4.8), Vector3(0, 2.2, 0), _plaster_mat)
	# Timber corner & mid beams
	for bx: float in [-2.9, 0.0, 2.9]:
		_add_mesh_box(root, Vector3(0.24, 3.1, 4.95), Vector3(bx, 2.2, 0), _wood_mat)
	_add_mesh_box(root, Vector3(6.0, 0.25, 5.05), Vector3(0, 3.65, 0), _wood_mat)
	# Stone chimney
	_add_mesh_box(root, Vector3(0.9, 5.6, 0.9), Vector3(-2.3, 3.2, -1.5), _stone_mat)

	# Door & glowing warm windows (use real F16 oak door + sconce + firewood)
	if ResourceLoader.exists("res://assets/models/f16/glb/SM_F16_Door_Oak_Strap_Hinged.glb"):
		_spawn_f16(root, "SM_F16_Door_Oak_Strap_Hinged.glb", Vector3(-0.55, 0.7, 2.43), Vector3.ONE, 0.0)
	else:
		_add_mesh_box(root, Vector3(1.15, 2.15, 0.16), Vector3(0, 1.45, 2.42), _wood_mat)
	_spawn_f16(root, "SM_F16_Torch_Sconce_Wall.glb", Vector3(0.85, 2.35, 2.45), Vector3.ONE, 0.0)
	_spawn_f16(root, "SM_F16_Firewood_Stack.glb", Vector3(2.4, 0.0, 2.9), Vector3.ONE, 15.0)
	_spawn_f16(root, "res://assets/models/f16/glb/SM_F16_Grass_Tuft_Wall_Foot.glb".get_file(), Vector3(-2.1, 0.0, 2.75), Vector3.ONE, 0.0)
	_spawn_f16(root, "SM_F16_Ivy_Climbing_Wall_4m.glb", Vector3(1.5, 0.3, -2.44), Vector3.ONE, 180.0)
	for wx: float in [-1.65, 1.65]:
		_add_mesh_box(root, Vector3(0.78, 0.82, 0.12), Vector3(wx, 2.15, 2.42), _window_mat)
		_add_mesh_box(root, Vector3(0.78, 0.82, 0.12), Vector3(wx, 2.15, -2.42), _window_mat)

	# Pitched overhanging roof
	var roof := MeshInstance3D.new()
	var prism := CylinderMesh.new()
	prism.top_radius = 0.05; prism.bottom_radius = 4.7; prism.height = 2.7; prism.radial_segments = 4
	prism.material = _roof_mat
	roof.mesh = prism; roof.rotation_degrees.y = 45.0; roof.scale = Vector3(1.18, 1.0, 1.05)
	roof.position = Vector3(0, 5.05, 0)
	root.add_child(roof)

	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.66, 0.28); l.light_energy = 1.6; l.omni_range = 8.5
	l.position = Vector3(0.9, 2.7, 2.8)
	root.add_child(l)
	var occ := OccluderInstance3D.new()
	var box_occ := BoxOccluder3D.new(); box_occ.size = Vector3(5.6, 2.8, 4.6)
	occ.occluder = box_occ; occ.position = Vector3(0, 2.1, 0)
	root.add_child(occ)
	return root


func create_market_stall(pos: Vector3, rot_y: float) -> Node3D:
	ensure_materials()
	var f16 := "res://assets/models/f16/glb/SM_F16_Market_Stall_Bread_Cheese.glb"
	if ResourceLoader.exists(f16):
		var root_m := Node3D.new(); root_m.position = pos; root_m.rotation.y = rot_y
		var inst := (load(f16) as PackedScene).instantiate()
		root_m.add_child(inst)
		_add_box_col(root_m, Vector3(2.4, 2.0, 1.1), Vector3(0, 1.0, 0))
		return root_m
	var root := Node3D.new()
	root.position = pos; root.rotation.y = rot_y
	_add_solid_box(root, Vector3(3.0, 1.0, 1.2), Vector3(0, 0.5, 0), _wood_mat)
	_add_mesh_box(root, Vector3(0.18, 2.5, 0.18), Vector3(-1.35, 1.25, -0.5), _wood_mat)
	_add_mesh_box(root, Vector3(0.18, 2.5, 0.18), Vector3(1.35, 1.25, -0.5), _wood_mat)
	_add_mesh_box(root, Vector3(3.4, 0.16, 1.8), Vector3(0, 2.55, 0.1), _roof_mat)
	return root


func create_well(pos: Vector3) -> Node3D:
	ensure_materials()
	var f16 := "res://assets/models/f16/glb/SM_F16_Well_Stone_Windlass.glb"
	if ResourceLoader.exists(f16):
		var root_w := Node3D.new(); root_w.position = pos
		var inst := (load(f16) as PackedScene).instantiate()
		root_w.add_child(inst)
		_add_box_col(root_w, Vector3(1.8, 1.8, 1.8), Vector3(0, 0.9, 0))
		return root_w
	var root := Node3D.new()
	root.position = pos
	_add_solid_cylinder(root, 1.6, 1.0, Vector3(0, 0.5, 0), _dark_stone_mat)
	_add_mesh_box(root, Vector3(0.22, 2.2, 0.22), Vector3(-1.25, 1.6, 0), _wood_mat)
	_add_mesh_box(root, Vector3(0.22, 2.2, 0.22), Vector3(1.25, 1.6, 0), _wood_mat)
	_add_mesh_box(root, Vector3(2.9, 0.4, 1.9), Vector3(0, 2.8, 0), _roof_mat)
	return root


func create_watchtower(pos: Vector3, radius: float = 3.6, height: float = 13.0) -> Node3D:
	ensure_materials()
	var tower_res: PackedScene = castle_tower_scene
	if not tower_res and ResourceLoader.exists("res://assets/models/f16/glb/SM_F16_Tower_Round_r400.glb"):
		tower_res = load("res://assets/models/f16/glb/SM_F16_Tower_Round_r400.glb") as PackedScene
	if tower_res:
		var root_t := Node3D.new(); root_t.position = pos
		var sc := radius / 4.2
		var tier_h := 11.5 * sc
		var tiers := 1 if height <= 15.5 else 2
		for t: int in range(tiers):
			var inst := tower_res.instantiate() as Node3D
			inst.scale = Vector3.ONE * sc
			inst.position.y = (2.15 * sc) + float(t) * tier_h
			inst.rotation_degrees.y = float(t) * 45.0
			root_t.add_child(inst)
		var total_h := 15.8 * sc + float(tiers - 1) * tier_h
		var roof_p := "res://assets/models/f16/glb/SM_F16_Roof_Cone_Slate_r350_Flagstaff.glb" if radius >= 4.2 else "res://assets/models/f16/glb/SM_F16_Roof_Cone_Slate_r470.glb"
		if ResourceLoader.exists(roof_p):
			var roof_i := (load(roof_p) as PackedScene).instantiate() as Node3D
			var roof_sc := sc * (1.28 if radius >= 4.2 else 1.02)
			roof_i.scale = Vector3.ONE * roof_sc
			roof_i.position.y = total_h - 0.15
			root_t.add_child(roof_i)
		_spawn_f16(root_t, "SM_F16_Grass_Tuft_Wall_Foot.glb", Vector3(0.0, 0.0, radius + 0.35), Vector3.ONE, 0.0)
		_spawn_f16(root_t, "SM_F16_Torch_Sconce_Wall.glb", Vector3(0.0, 2.8, radius + 0.25), Vector3.ONE, 0.0)
		_add_cyl_col(root_t, 4.65 * sc, total_h, Vector3(0, total_h * 0.5, 0))
		return root_t

	var root := Node3D.new()
	root.position = pos
	_add_solid_cylinder(root, radius + 0.65, 2.2, Vector3(0, 1.1, 0), _dark_stone_mat)
	_add_solid_cylinder(root, radius, height, Vector3(0, height * 0.5, 0), _stone_mat)
	_add_solid_cylinder(root, radius + 0.45, 1.0, Vector3(0, height + 0.3, 0), _dark_stone_mat)
	for i: int in range(8):
		var a := float(i) * TAU / 8.0
		_add_mesh_box(root, Vector3(1.15, 1.15, 0.95), Vector3(cos(a) * radius, height + 1.35, sin(a) * radius), _dark_stone_mat)
	return root


func create_wall_segment(pos: Vector3, size: Vector3, along_x: bool, walkable_top: bool = false, parapet_side: int = 0) -> Node3D:
	ensure_materials()
	if castle_wall_scene:
		var inst := castle_wall_scene.instantiate() as Node3D
		inst.position = pos
		return inst

	var f16_10 := "res://assets/models/f16/glb/SM_F16_Curtain_Wall_10m.glb"
	var f16_5 := "res://assets/models/f16/glb/SM_F16_Curtain_Wall_5m.glb"
	if ResourceLoader.exists(f16_10) and ResourceLoader.exists(f16_5):
		var root_w := Node3D.new()
		root_w.position = pos
		if not along_x:
			root_w.rotation_degrees.y = 90.0
		var w_len := size.x if along_x else size.z
		var h_scale := clampf(size.y / 8.2, 0.65, 1.35)
		var cursor := -w_len * 0.5
		while cursor < w_len * 0.5 - 0.5:
			var rem := w_len * 0.5 - cursor
			var use_10 := rem >= 7.5
			var seg_len := 10.0 if use_10 else 5.0
			var seg_path := f16_10 if use_10 else f16_5
			var seg := (load(seg_path) as PackedScene).instantiate() as Node3D
			seg.position = Vector3(cursor, 0.0, 1.2)
			seg.scale = Vector3(minf(rem / seg_len, 1.0) if not use_10 and rem < 5.0 else 1.0, h_scale, 1.0)
			root_w.add_child(seg)
			if use_10:
				_spawn_f16(root_w, "SM_F16_Wall_Buttress_Flat.glb", Vector3(cursor + 5.0, 0.0, 1.3), Vector3.ONE * 1.4, 0.0)
				if int(absf(cursor)) % 20 == 0:
					_spawn_f16(root_w, "SM_F16_Ivy_Climbing_Wall_4m.glb", Vector3(cursor + 3.0, 0.2, 1.32), Vector3.ONE, 0.0)
					_spawn_f16(root_w, "SM_F16_Grass_Tuft_Wall_Foot.glb", Vector3(cursor + 6.5, 0.0, 1.5), Vector3.ONE, 0.0)
			cursor += seg_len
		if walkable_top:
			var deck_h := 6.37 * h_scale
			_add_box_col(root_w, Vector3(w_len, deck_h, 2.55), Vector3(0, deck_h * 0.5, 0.0))
			if parapet_side != 0:
				_add_box_col(root_w, Vector3(w_len, 2.0, 0.45), Vector3(0, deck_h + 1.0, float(parapet_side) * 1.05))
		else:
			_add_box_col(root_w, Vector3(w_len, size.y, 2.8), Vector3(0, size.y * 0.5, 0.0))
		var occ_w := OccluderInstance3D.new()
		var box_occ_w := BoxOccluder3D.new(); box_occ_w.size = Vector3(w_len, size.y * 0.85, 1.6)
		occ_w.occluder = box_occ_w; occ_w.position = Vector3(0, size.y * 0.45, 0.0)
		root_w.add_child(occ_w)
		return root_w

	var root := Node3D.new()
	root.position = pos
	var base_sz := Vector3(size.x, 1.4, size.z + 0.7) if along_x else Vector3(size.x + 0.7, 1.4, size.z)
	_add_mesh_box(root, base_sz, Vector3(0, 0.7, 0), _dark_stone_mat)
	_add_solid_box(root, size, Vector3(0, size.y * 0.5, 0), _stone_mat)

	var length := size.x if along_x else size.z
	var count := int(length / 2.6)
	var start := -length * 0.5 + 1.3
	for i: int in range(count):
		var off := start + float(i) * 2.6
		var mp := Vector3(off, size.y + 0.55, 0) if along_x else Vector3(0, size.y + 0.55, off)
		var ms := Vector3(1.25, 1.15, size.z + 0.18) if along_x else Vector3(size.x + 0.18, 1.15, 1.25)
		_add_mesh_box(root, ms, mp, _dark_stone_mat)
	return root


func create_goblin_tent(pos: Vector3, rot_y: float) -> Node3D:
	ensure_materials()
	if goblin_tent_scene:
		var inst := goblin_tent_scene.instantiate() as Node3D
		inst.position = pos; inst.rotation.y = rot_y
		return inst

	if ResourceLoader.exists("res://assets/models/f16/glb/SM_F16_Smithy_Lean_To_Frame.glb"):
		var root_s := Node3D.new(); root_s.position = pos; root_s.rotation.y = rot_y
		_spawn_f16(root_s, "SM_F16_Smithy_Lean_To_Frame.glb", Vector3.ZERO, Vector3.ONE, 0.0)
		_spawn_f16(root_s, "SM_F16_Hay_Pile_Loose.glb", Vector3(-0.8, 0.0, 1.1), Vector3.ONE, 20.0)
		_spawn_f16(root_s, "SM_F16_Barrel_Oak_Hooped.glb", Vector3(1.4, 0.0, 0.8), Vector3.ONE, 0.0)
		_spawn_f16(root_s, "SM_F16_Crate_Timber.glb", Vector3(1.6, 0.0, 1.8), Vector3.ONE, 35.0)
		_add_box_col(root_s, Vector3(4.5, 2.8, 3.0), Vector3(0, 1.4, 1.4))
		return root_s

	var root := Node3D.new()
	root.position = pos; root.rotation.y = rot_y
	var cone := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.12; cm.bottom_radius = 2.7; cm.height = 3.3; cm.radial_segments = 7
	cone.mesh = _displace_mesh(cm, 0.16, 0.08, 777)
	cone.material_override = _tent_mat
	cone.position = Vector3(0, 1.65, 0)
	root.add_child(cone)

	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new(); cyl.radius = 2.3; cyl.height = 2.6
	cs.shape = cyl; cs.position = Vector3(0, 1.3, 0)
	sb.add_child(cs); root.add_child(sb)
	return root


func create_palisade_segment(pos: Vector3, rot_y: float, width: float = 4.2) -> Node3D:
	ensure_materials()
	var root := Node3D.new()
	root.position = pos; root.rotation.y = rot_y
	var logs := 5
	var step := width / float(logs)
	if _palisade_meshes.is_empty():
		for h_idx: int in range(2):
			var cm := CylinderMesh.new()
			cm.top_radius = 0.08; cm.bottom_radius = 0.34; cm.height = 3.2 + float(h_idx) * 0.5; cm.radial_segments = 7
			cm.material = _wood_mat
			_palisade_meshes.append(cm)
	for i: int in range(logs):
		var lx := -width * 0.5 + step * (float(i) + 0.5)
		var h_idx := i % 2
		var h := 3.2 + float(h_idx) * 0.5
		var log_m := MeshInstance3D.new()
		log_m.mesh = _palisade_meshes[h_idx]; log_m.position = Vector3(lx, h * 0.5, 0)
		log_m.visibility_range_end = 90.0; log_m.visibility_range_end_margin = 10.0
		root.add_child(log_m)

	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new(); box.size = Vector3(width, 3.2, 0.7)
	cs.shape = box; cs.position = Vector3(0, 1.6, 0)
	sb.add_child(cs); root.add_child(sb)
	return root


func create_brazier(pos: Vector3, with_particles: bool = false) -> Node3D:
	ensure_materials()
	var root := Node3D.new()
	root.position = pos
	var f16_cresset := "res://assets/models/f16/glb/SM_F16_Torch_Post_Cresset.glb"
	if ResourceLoader.exists(f16_cresset):
		var c_inst := (load(f16_cresset) as PackedScene).instantiate() as Node3D
		root.add_child(c_inst)
	else:
		_add_solid_cylinder(root, 1.1, 0.9, Vector3(0, 0.45, 0), _dark_stone_mat)
		var flame := MeshInstance3D.new()
		var sph := SphereMesh.new(); sph.radius = 0.35; sph.height = 0.65; sph.material = _fire_mat
		flame.mesh = sph; flame.position = Vector3(0, 1.1, 0)
		root.add_child(flame)

	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.54, 0.18); light.light_energy = 3.4; light.omni_range = 15.0
	light.position = Vector3(0, 1.9, 0)
	root.add_child(light)

	if with_particles:
		var gp := GPUParticles3D.new()
		gp.amount = 24; gp.lifetime = 1.8; gp.position = Vector3(0, 1.5, 0)
		var pm := ParticleProcessMaterial.new()
		pm.direction = Vector3(0, 1, 0); pm.spread = 22.0
		pm.initial_velocity_min = 1.2; pm.initial_velocity_max = 2.6; pm.gravity = Vector3(0, 0.6, 0)
		gp.process_material = pm
		var qm := SphereMesh.new(); qm.radius = 0.06; qm.height = 0.12; qm.material = _fire_mat
		gp.draw_pass_1 = qm
		root.add_child(gp)
	return root


func create_f16_gatehouse(pos: Vector3, gate_title: String = "Castle Gate") -> Node3D:
	ensure_materials()
	var root := Node3D.new()
	root.position = pos
	_spawn_f16(root, "SM_F16_Gatehouse_Block.glb", Vector3(0, 0, 4.5), Vector3.ONE, 0.0)
	_spawn_f16(root, "SM_F16_Winch_Portcullis_Chains.glb", Vector3(0, 6.4, 0.5), Vector3.ONE, 0.0)
	_spawn_f16(root, "SM_F16_Shield_Gate_Arms_Large.glb", Vector3(0, 7.6, 5.15), Vector3.ONE, 0.0)
	_spawn_f16(root, "SM_F16_Gate_Drum_r290.glb", Vector3(-4.7, 1.2, 3.4), Vector3(0.95, 2.4, 0.95), 0.0)
	_spawn_f16(root, "SM_F16_Gate_Drum_r290.glb", Vector3(4.7, 1.2, 3.4), Vector3(0.95, 2.4, 0.95), 0.0)
	_spawn_f16(root, "SM_F16_Banner_Gate_Arms.glb", Vector3(-5.8, 9.2, 5.15), Vector3.ONE * 1.2, 0.0)
	_spawn_f16(root, "SM_F16_Banner_Gate_Arms.glb", Vector3(5.8, 9.2, 5.15), Vector3.ONE * 1.2, 0.0)
	_spawn_f16(root, "SM_F16_Torch_Sconce_Wall.glb", Vector3(-2.8, 3.2, 5.2), Vector3.ONE, 0.0)
	_spawn_f16(root, "SM_F16_Torch_Sconce_Wall.glb", Vector3(2.8, 3.2, 5.2), Vector3.ONE, 0.0)
	for cz_off: float in [4.5, 8.2, 11.9]:
		_spawn_f16(root, "SM_F16_Gate_Causeway_Stone.glb", Vector3(0, 0.02, cz_off), Vector3.ONE, 0.0)
	# Interactive [E] Gate inside the front archway
	var gate := CastleGateInteractable.new()
	gate.gate_title = gate_title
	gate.position = Vector3(0, 0.0, 3.2)
	root.add_child(gate)
	# Flanking gatehouse side collisions + round drum towers leaving 3.2m central archway open
	_add_box_col(root, Vector3(5.5, 11.0, 9.5), Vector3(-6.0, 5.5, 0))
	_add_box_col(root, Vector3(5.5, 11.0, 9.5), Vector3(6.0, 5.5, 0))
	_add_cyl_col(root, 3.0, 13.5, Vector3(-4.7, 6.75, 3.4))
	_add_cyl_col(root, 3.0, 13.5, Vector3(4.7, 6.75, 3.4))
	return root


func create_loot_chest(pos: Vector3) -> Node3D:
	var chest := ChestInteractable.new()
	chest.position = pos
	return chest


func create_forge(pos: Vector3, rot_y: float) -> Node3D:
	ensure_materials()
	var f16_forge := "res://assets/models/f16/glb/SM_F16_Forge_Stone_Hearth.glb"
	var f16_anvil := "res://assets/models/f16/glb/SM_F16_Anvil_On_Oak_Stump.glb"
	if ResourceLoader.exists(f16_forge):
		var root_f := Node3D.new(); root_f.position = pos; root_f.rotation.y = rot_y
		_spawn_f16(root_f, "SM_F16_Smithy_Lean_To_Frame.glb", Vector3(0, 0, -1.0), Vector3.ONE, 0.0)
		root_f.add_child((load(f16_forge) as PackedScene).instantiate())
		if ResourceLoader.exists(f16_anvil):
			var anv := (load(f16_anvil) as PackedScene).instantiate() as Node3D
			anv.position = Vector3(1.4, 0, 1.2)
			root_f.add_child(anv)
		_spawn_f16(root_f, "SM_F16_Bellows_Great_Leather.glb", Vector3(-1.3, 0, 0.3), Vector3.ONE, 25.0)
		_spawn_f16(root_f, "SM_F16_Trough_Quench_Oak.glb", Vector3(2.1, 0, 0.4), Vector3.ONE, 90.0)
		_spawn_f16(root_f, "SM_F16_Grindstone_Cradle_Crank.glb", Vector3(-1.8, 0, 1.7), Vector3.ONE, -30.0)
		_spawn_f16(root_f, "SM_F16_Rack_Tools_Smithy_Wall.glb", Vector3(0.0, 1.5, -0.9), Vector3.ONE, 0.0)
		var forge_l := OmniLight3D.new(); forge_l.light_color = Color(1.0, 0.48, 0.14); forge_l.light_energy = 2.8; forge_l.omni_range = 10.0
		forge_l.position = Vector3(0, 1.4, 0.5); root_f.add_child(forge_l)
		_add_box_col(root_f, Vector3(2.4, 2.2, 2.0), Vector3(0, 1.1, 0))
		return root_f
	var root := Node3D.new()
	root.position = pos; root.rotation.y = rot_y
	_add_solid_box(root, Vector3(4.5, 0.4, 4.0), Vector3(0, 0.2, 0), _dark_stone_mat)
	_add_solid_box(root, Vector3(1.8, 2.8, 1.4), Vector3(-1.2, 1.6, -1.0), _stone_mat)
	_add_mesh_box(root, Vector3(0.9, 0.7, 0.4), Vector3(-1.2, 1.1, -0.25), _fire_mat)
	_add_solid_box(root, Vector3(0.8, 0.7, 0.5), Vector3(0.8, 0.75, 0.4), _dark_stone_mat)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.48, 0.14); l.light_energy = 2.8; l.omni_range = 10.0
	l.position = Vector3(-1.0, 1.5, 0.2)
	root.add_child(l)
	return root


func create_bridge(pos: Vector3, rot_y: float, length: float = 10.0, width: float = 5.2) -> Node3D:
	ensure_materials()
	var f16 := "res://assets/models/f16/glb/SM_F16_Bridge_Timber_Ditch.glb"
	if ResourceLoader.exists(f16):
		var root_b := Node3D.new(); root_b.position = pos; root_b.rotation.y = rot_y
		var inst := (load(f16) as PackedScene).instantiate() as Node3D
		inst.scale = Vector3(width / 3.6, 1.0, length / 10.0)
		inst.position.z = -length * 0.5
		root_b.add_child(inst)
		_add_box_col(root_b, Vector3(width, 0.35, length), Vector3(0, 0.18, 0))
		return root_b
	var root := Node3D.new()
	root.position = pos; root.rotation.y = rot_y
	_add_solid_box(root, Vector3(width, 0.35, length), Vector3(0, 0.18, 0), _wood_mat)
	for sx: float in [-width * 0.46, width * 0.46]:
		_add_solid_box(root, Vector3(0.25, 1.0, length), Vector3(sx, 0.7, 0), _wood_mat)
	return root


func create_obelisk(pos: Vector3) -> Node3D:
	ensure_materials()
	var root := Node3D.new()
	root.position = pos
	var col_p := "res://assets/models/dungeon/Column.glb"
	if ResourceLoader.exists(col_p):
		var col := (load(col_p) as PackedScene).instantiate() as Node3D
		col.scale = Vector3(1.1, 1.6, 1.1)
		root.add_child(col)
		_spawn_f16(root, "SM_F16_Rock_Field_Small.glb", Vector3(0.4, 0.0, 0.4), Vector3.ONE, 30.0)
		_spawn_f16(root, "SM_F16_Torch_Post_Cresset.glb", Vector3(1.1, 0.0, 0.0), Vector3.ONE, 0.0)
		_add_cyl_col(root, 0.75, 4.5, Vector3(0, 2.25, 0))
		return root
	_add_solid_box(root, Vector3(1.8, 0.8, 1.8), Vector3(0, 0.4, 0), _dark_stone_mat)
	_add_solid_box(root, Vector3(1.0, 4.2, 1.0), Vector3(0, 2.9, 0), _stone_mat)
	_add_mesh_box(root, Vector3(0.5, 0.5, 0.5), Vector3(0, 5.2, 0), _window_mat)
	return root


func _load_cached(path: String) -> PackedScene:
	if _scene_cache.has(path):
		return _scene_cache[path] as PackedScene
	if not ResourceLoader.exists(path):
		return null
	var packed := load(path) as PackedScene
	_scene_cache[path] = packed
	return packed


func _spawn_f16(parent: Node3D, file_name: String, pos: Vector3, sc: Vector3, rot_y_deg: float) -> void:
	var path := "res://assets/models/f16/glb/" + file_name
	var packed := _load_cached(path)
	if not packed:
		return
	var inst := packed.instantiate() as Node3D
	inst.position = pos
	inst.scale = sc
	inst.rotation_degrees.y = rot_y_deg
	var no_shadow := ("Grass" in file_name or "Ivy" in file_name or "Hay" in file_name or "Firewood" in file_name)
	_apply_mesh_cull(inst, 65.0, no_shadow)
	parent.add_child(inst)


func _apply_mesh_cull(node: Node, max_dist: float, disable_shadow: bool) -> void:
	if node is GeometryInstance3D:
		var gi := node as GeometryInstance3D
		if gi.visibility_range_end <= 0.0:
			gi.visibility_range_end = max_dist
			gi.visibility_range_end_margin = 8.0
		if disable_shadow:
			gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c: Node in node.get_children():
		_apply_mesh_cull(c, max_dist, disable_shadow)


func create_grass_tuft_mesh() -> Mesh:
	ensure_materials()
	var f16_grass := "res://assets/models/f16/glb/SM_F16_Grass_Patch_Meadow_2m.glb"
	if ResourceLoader.exists(f16_grass):
		var m := _extract_first_mesh(load(f16_grass) as PackedScene)
		if m:
			return m
	var q1 := QuadMesh.new(); q1.size = Vector2(0.85, 0.65); q1.material = _leaf_mat
	var arr := ArrayMesh.new()
	arr.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _offset_arrays(q1.get_mesh_arrays(), Vector3(0, 0.3, 0)))
	arr.surface_set_material(0, _leaf_mat)
	return arr


func create_pine_tree_mesh() -> Mesh:
	ensure_materials()
	var f16_tree := "res://assets/models/f16/glb/SM_F16_Tree_Oak_11m.glb"
	if ResourceLoader.exists(f16_tree):
		var m := _extract_first_mesh(load(f16_tree) as PackedScene)
		if m:
			return m
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.20; trunk.bottom_radius = 0.38; trunk.height = 2.8; trunk.radial_segments = 7
	var arr_mesh := ArrayMesh.new()
	arr_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _offset_arrays(trunk.get_mesh_arrays(), Vector3(0, 1.4, 0)))
	arr_mesh.surface_set_material(0, _wood_mat)

	# 4 Organic Displaced Foliage Clusters
	for tier: int in range(4):
		var cl := SphereMesh.new()
		var r := 2.1 - float(tier) * 0.42
		cl.radius = r; cl.height = r * 1.45; cl.radial_segments = 9; cl.rings = 5
		var disp := _displace_mesh(cl, 0.26, 1.4, 100 + tier * 31)
		arr_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _offset_arrays(disp.surface_get_arrays(0), Vector3(0, 2.8 + float(tier) * 1.35, 0)))
		arr_mesh.surface_set_material(tier + 1, _leaf_mat)
	return arr_mesh


func create_rock_mesh() -> Mesh:
	ensure_materials()
	var f16_rock := "res://assets/models/f16/glb/SM_F16_Rock_Field_Large.glb"
	if ResourceLoader.exists(f16_rock):
		var m := _extract_first_mesh(load(f16_rock) as PackedScene)
		if m:
			return m
	var sph := SphereMesh.new()
	sph.radius = 1.0; sph.height = 1.45; sph.radial_segments = 12; sph.rings = 8
	var disp := _displace_mesh(sph, 0.32, 1.1, 909)
	disp.surface_set_material(0, _rock_mat)
	return disp


func _extract_first_mesh(packed: PackedScene) -> Mesh:
	if not packed:
		return null
	var inst := packed.instantiate()
	var found := _find_mesh_recursive(inst)
	var dup: Mesh = found.duplicate() if found else null
	inst.free()
	return dup


func _find_mesh_recursive(node: Node) -> Mesh:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh:
		return (node as MeshInstance3D).mesh
	for c: Node in node.get_children():
		var m := _find_mesh_recursive(c)
		if m:
			return m
	return null


func create_stone_stair(pos: Vector3, rot_y_deg: float = 0.0, scale_y: float = 1.0) -> Node3D:
	ensure_materials()
	var root := Node3D.new()
	root.position = pos
	root.rotation_degrees.y = rot_y_deg
	var stair_path := "res://assets/models/f16/glb/SM_F16_Stair_Wall_Walk_Stone.glb"
	var packed := _load_cached(stair_path)
	if packed:
		var inst := packed.instantiate() as Node3D
		inst.scale = Vector3(1.0, scale_y, 1.0)
		root.add_child(inst)
	# Smooth invisible ramp collider matching SM_F16_Stair_Wall_Walk_Stone (x: 0..1.62, y: 0..6.4, z: 0..-8.98)
	var rise := 6.4 * scale_y
	var run := 8.98
	var ramp_len := sqrt(rise * rise + run * run)
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.65, 0.45, ramp_len)
	cs.shape = box
	cs.position = Vector3(0.81, rise * 0.5 - 0.12, -run * 0.5)
	cs.rotation.x = atan2(rise, run)
	sb.add_child(cs)
	root.add_child(sb)
	return root


func _add_box_col(parent: Node3D, sz: Vector3, pos: Vector3) -> void:
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new(); b.size = sz
	cs.shape = b; cs.position = pos
	sb.add_child(cs); parent.add_child(sb)


func _add_cyl_col(parent: Node3D, r: float, h: float, pos: Vector3) -> void:
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var c := CylinderShape3D.new(); c.radius = r; c.height = h
	cs.shape = c; cs.position = pos
	sb.add_child(cs); parent.add_child(sb)


func _displace_mesh(base_mesh: PrimitiveMesh, amp: float, freq: float, seed_val: int) -> ArrayMesh:
	var n := FastNoiseLite.new()
	n.seed = seed_val; n.frequency = freq; n.fractal_octaves = 3
	var arrays: Array = base_mesh.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i: int in range(verts.size()):
		var v := verts[i]
		var d := n.get_noise_3dv(v) * amp
		verts[i] = v + v.normalized() * d
	arrays[Mesh.ARRAY_VERTEX] = verts
	var st := SurfaceTool.new()
	var tmp := ArrayMesh.new()
	tmp.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	st.create_from(tmp, 0)
	st.generate_normals()
	return st.commit()


func _offset_arrays(arrays: Array, offset: Vector3) -> Array:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i: int in range(verts.size()):
		verts[i] += offset
	arrays[Mesh.ARRAY_VERTEX] = verts
	return arrays


func _add_solid_box(parent: Node3D, sz: Vector3, pos: Vector3, mat: Material) -> void:
	_add_mesh_box(parent, sz, pos, mat)
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new(); b.size = sz
	cs.shape = b; cs.position = pos
	sb.add_child(cs); parent.add_child(sb)


func _add_mesh_box(parent: Node3D, sz: Vector3, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new(); bm.size = sz; bm.material = mat
	mi.mesh = bm; mi.position = pos
	parent.add_child(mi)


func _add_solid_cylinder(parent: Node3D, r: float, h: float, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new(); cm.top_radius = r; cm.bottom_radius = r; cm.height = h; cm.radial_segments = 14; cm.material = mat
	mi.mesh = cm; mi.position = pos
	parent.add_child(mi)
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var c := CylinderShape3D.new(); c.radius = r; c.height = h
	cs.shape = c; cs.position = pos
	sb.add_child(cs); parent.add_child(sb)
