@tool
extends Node3D

## Procedurally constructs a heavy, weathered medieval/gothic fortress
## with procedural PBR stone/wood/iron textures, normal maps, buttresses,
## machicolations, iron braziers, and a grand Keep.

var _stone_mat: StandardMaterial3D
var _dark_stone_mat: StandardMaterial3D
var _cobble_mat: StandardMaterial3D
var _wood_mat: StandardMaterial3D
var _roof_mat: StandardMaterial3D
var _banner_mat: StandardMaterial3D
var _iron_mat: StandardMaterial3D
var _dark_void_mat: StandardMaterial3D
var _torch_flame_mat: StandardMaterial3D

var _torch_lights: Array[OmniLight3D] = []
var _floating_candles: Array[Node3D] = []
var _flicker_time: float = 0.0


func _ready() -> void:
	_clear_generated()
	_init_materials()
	_build_castle()


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	_flicker_time += delta * 6.8
	for i in range(_torch_lights.size()):
		var light: OmniLight3D = _torch_lights[i]
		if is_instance_valid(light):
			light.light_energy = 3.2 + sin(_flicker_time + i * 1.7) * 0.45 + cos(_flicker_time * 2.4 + i) * 0.25
	for i in range(_floating_candles.size()):
		var c: Node3D = _floating_candles[i]
		if is_instance_valid(c):
			c.position.y += sin(_flicker_time * 0.35 + i * 1.3) * 0.004


func _clear_generated() -> void:
	_torch_lights.clear()
	_floating_candles.clear()
	for child in get_children():
		if child.name == "GeneratedCastle":
			remove_child(child)
			child.queue_free()


func _init_materials() -> void:
	# Procedural seamless stone noise & normal maps (no external images needed)
	var stone_albedo := _make_noise_tex(256, 256, FastNoiseLite.TYPE_CELLULAR, 0.055, 3, Color(0.24, 0.23, 0.22), Color(0.39, 0.37, 0.35), false)
	var stone_normal := _make_noise_tex(256, 256, FastNoiseLite.TYPE_CELLULAR, 0.055, 3, Color.BLACK, Color.WHITE, true)

	var grit_albedo := _make_noise_tex(256, 256, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.08, 4, Color(0.14, 0.14, 0.15), Color(0.27, 0.26, 0.25), false)
	var grit_normal := _make_noise_tex(256, 256, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.08, 4, Color.BLACK, Color.WHITE, true)

	var cobble_albedo := _make_noise_tex(256, 256, FastNoiseLite.TYPE_CELLULAR, 0.09, 2, Color(0.13, 0.13, 0.12), Color(0.28, 0.26, 0.24), false)
	var cobble_normal := _make_noise_tex(256, 256, FastNoiseLite.TYPE_CELLULAR, 0.09, 2, Color.BLACK, Color.WHITE, true)

	var wood_albedo := _make_noise_tex(128, 128, FastNoiseLite.TYPE_PERLIN, 0.12, 3, Color(0.13, 0.08, 0.05), Color(0.25, 0.16, 0.09), false)
	var wood_normal := _make_noise_tex(128, 128, FastNoiseLite.TYPE_PERLIN, 0.12, 3, Color.BLACK, Color.WHITE, true)

	_stone_mat = _make_pbr_mat(stone_albedo, stone_normal, 0.92, 0.04, 3.2, Vector3(0.35, 0.35, 0.35))
	_dark_stone_mat = _make_pbr_mat(grit_albedo, grit_normal, 0.95, 0.08, 2.8, Vector3(0.4, 0.4, 0.4))
	_cobble_mat = _make_pbr_mat(cobble_albedo, cobble_normal, 0.90, 0.06, 3.6, Vector3(0.25, 0.25, 0.25))
	_wood_mat = _make_pbr_mat(wood_albedo, wood_normal, 0.86, 0.05, 2.2, Vector3(0.8, 0.8, 0.8))

	_roof_mat = _make_pbr_mat(grit_albedo, grit_normal, 0.68, 0.22, 2.0, Vector3(0.5, 0.5, 0.5))
	_roof_mat.albedo_color = Color(0.45, 0.48, 0.55)

	_banner_mat = _make_pbr_mat(grit_albedo, grit_normal, 0.88, 0.05, 1.2, Vector3(1.0, 1.0, 1.0))
	_banner_mat.albedo_color = Color(0.52, 0.12, 0.12)

	_iron_mat = _make_pbr_mat(grit_albedo, grit_normal, 0.38, 0.88, 1.8, Vector3(1.0, 1.0, 1.0))
	_iron_mat.albedo_color = Color(0.35, 0.37, 0.40)

	_dark_void_mat = StandardMaterial3D.new()
	_dark_void_mat.albedo_color = Color(0.03, 0.03, 0.04)
	_dark_void_mat.roughness = 1.0

	_torch_flame_mat = StandardMaterial3D.new()
	_torch_flame_mat.albedo_color = Color(1.0, 0.55, 0.14)
	_torch_flame_mat.emission_enabled = true
	_torch_flame_mat.emission = Color(1.0, 0.48, 0.10)
	_torch_flame_mat.emission_energy_multiplier = 5.0


func _make_noise_tex(w: int, h: int, noise_type: FastNoiseLite.NoiseType, freq: float, octaves: int, col_a: Color, col_b: Color, as_normal: bool) -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.noise_type = noise_type
	noise.frequency = freq
	noise.fractal_octaves = octaves
	if noise_type == FastNoiseLite.TYPE_CELLULAR:
		noise.cellular_distance_function = FastNoiseLite.DISTANCE_MANHATTAN
		noise.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB

	var tex := NoiseTexture2D.new()
	tex.width = w
	tex.height = h
	tex.seamless = true
	tex.noise = noise
	if as_normal:
		tex.as_normal_map = true
		tex.bump_strength = 6.5
	else:
		var grad := Gradient.new()
		grad.set_color(0, col_a)
		grad.set_color(1, col_b)
		tex.color_ramp = grad
	return tex


func _make_pbr_mat(albedo_tex: Texture2D, normal_tex: Texture2D, rough: float, metal: float, normal_scale: float, uv_scale: Vector3) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = albedo_tex
	mat.normal_enabled = true
	mat.normal_texture = normal_tex
	mat.normal_scale = normal_scale
	mat.roughness = rough
	mat.metallic = metal
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = uv_scale
	return mat


func _build_castle() -> void:
	var nav_region := NavigationRegion3D.new()
	nav_region.name = "GeneratedCastle"
	var nav_mesh := NavigationMesh.new()
	nav_mesh.agent_radius = 0.55
	nav_mesh.agent_height = 1.9
	nav_mesh.agent_max_climb = 0.45
	nav_mesh.agent_max_slope = 48.0
	nav_region.navigation_mesh = nav_mesh
	add_child(nav_region)
	var root := nav_region

	# Massive 76x76 cobblestone courtyard & raised royal stone causeway
	_add_box(root, "CourtyardFloor", Vector3(76, 0.25, 76), Vector3(0, -0.06, 0), _cobble_mat)
	_add_box(root, "RoyalCauseway", Vector3(7.0, 0.30, 56), Vector3(0, -0.02, 12), _stone_mat)
	_add_box(root, "CausewayTrimL", Vector3(0.55, 0.36, 56), Vector3(-3.75, 0.0, 12), _dark_stone_mat)
	_add_box(root, "CausewayTrimR", Vector3(0.55, 0.36, 56), Vector3(3.75, 0.0, 12), _dark_stone_mat)

	# 4 Colossal Corner Bastion Towers
	var tower_positions: Array[Vector3] = [
		Vector3(-38, 0, -38),
		Vector3(38, 0, -38),
		Vector3(-38, 0, 38),
		Vector3(38, 0, 38),
	]
	for i: int in range(tower_positions.size()):
		_build_heavy_tower(root, "CornerBastion_%d" % i, tower_positions[i], 5.5, 18.0, true)

	# Massive Curtain Walls (North Wall split open behind Keep so passage is 100% clear!)
	_build_heavy_wall(root, "NorthWallWest", Vector3(-25.5, 0, -38), Vector3(21.0, 10.5, 3.2), true)
	_build_heavy_wall(root, "NorthWallEast", Vector3(25.5, 0, -38), Vector3(21.0, 10.5, 3.2), true)
	_build_heavy_wall(root, "EastWall", Vector3(38, 0, 0), Vector3(3.2, 10.5, 70), false)
	_build_heavy_wall(root, "WestWall", Vector3(-38, 0, 0), Vector3(3.2, 10.5, 70), false)

	# South Wall split for grand Gatehouse (z = +38)
	_build_heavy_wall(root, "SouthWallWest", Vector3(-22.5, 0, 38), Vector3(25.0, 10.5, 3.2), true)
	_build_heavy_wall(root, "SouthWallEast", Vector3(22.5, 0, 38), Vector3(25.0, 10.5, 3.2), true)
	_build_gatehouse(root)

	# Grand Gothic Keep (z = -24.5)
	_build_keep(root)

	# Central Iron Brazier Shrine & Courtyard Props
	_build_central_brazier(root, Vector3(0, 0, 8))
	_build_courtyard_props(root)
	_build_courtyard_buildings(root)
	_build_merchant_stall(root, Vector3(-8.5, 0, 114.0))
	_build_magical_castle_details(root)
	_build_dungeon_wing(root, Vector3(0, 2.2, -48.5))
	_build_throne_room(root, Vector3(0, 2.2, -95.5))
	_build_ambient_embers(root, Vector3(0, 1.5, 8), Vector3(28, 2.0, 28))
	_build_ambient_embers(root, Vector3(0, 3.7, -48.5), Vector3(11, 2.0, 18))
	_build_ambient_embers(root, Vector3(0, 3.7, -95.5), Vector3(14, 2.0, 18))
	_build_outer_world(root)
	if not Engine.is_editor_hint():
		nav_region.call_deferred("bake_navigation_mesh", false)


func _build_heavy_tower(parent: Node3D, tower_name: String, pos: Vector3, radius: float, height: float, with_roof: bool) -> void:
	var tower := Node3D.new()
	tower.name = tower_name
	tower.position = pos
	parent.add_child(tower)

	# Stepped heavy battered foundation plinth
	_add_cylinder(tower, "PlinthLower", radius + 0.85, 1.8, Vector3(0, 0.9, 0), _dark_stone_mat)
	_add_cylinder(tower, "PlinthUpper", radius + 0.45, 2.8, Vector3(0, 1.4, 0), _dark_stone_mat)
	# Main stone shaft
	_add_cylinder(tower, "Shaft", radius, height, Vector3(0, height * 0.5, 0), _stone_mat)
	# Overhanging stone parapet / machicolation ring
	_add_cylinder(tower, "ParapetBase", radius + 0.55, 1.1, Vector3(0, height + 0.25, 0), _dark_stone_mat)
	_add_cylinder(tower, "ParapetWall", radius + 0.50, 1.0, Vector3(0, height + 1.2, 0), _stone_mat)

	# Narrow arrow slits
	for a: int in range(4):
		var ang := a * PI * 0.5
		var sx := sin(ang) * (radius + 0.02)
		var sz := cos(ang) * (radius + 0.02)
		var slit := _add_box(tower, "Slit_%d" % a, Vector3(0.25, 1.5, 0.25), Vector3(sx, height * 0.58, sz), _dark_void_mat, false)
		slit.rotation.y = ang

	if with_roof:
		var roof := CSGCylinder3D.new()
		roof.name = "SteepRoof"
		roof.radius = radius + 0.8
		roof.height = 6.2
		roof.cone = true
		roof.sides = 16
		roof.use_collision = true
		roof.material = _roof_mat
		roof.position = Vector3(0, height + 4.4, 0)
		tower.add_child(roof)

		# Iron finial spike
		_add_cylinder(tower, "Finial", 0.10, 1.6, Vector3(0, height + 7.9, 0), _iron_mat, false)


func _build_heavy_wall(parent: Node3D, wall_name: String, pos: Vector3, size: Vector3, along_x: bool) -> void:
	var wall := Node3D.new()
	wall.name = wall_name
	wall.position = pos
	parent.add_child(wall)

	# Battered heavy stone base
	var base_size := Vector3(size.x, 1.6, size.z + 0.9) if along_x else Vector3(size.x + 0.9, 1.6, size.z)
	_add_box(wall, "BasePlinth", base_size, Vector3(0, 0.8, 0), _dark_stone_mat)

	# Main thick wall body
	_add_box(wall, "Body", size, Vector3(0, size.y * 0.5, 0), _stone_mat)

	# Overhanging stone cornice
	var cornice_size := Vector3(size.x, 0.65, size.z + 0.6) if along_x else Vector3(size.x + 0.6, 0.65, size.z)
	_add_box(wall, "Cornice", cornice_size, Vector3(0, size.y - 0.1, 0), _dark_stone_mat)

	# Heavy Buttresses & Crenellations
	var length := size.x if along_x else size.z
	var buttress_count := int(length / 6.0)
	var b_start := -length * 0.5 + 3.0
	for i: int in range(buttress_count):
		var offset := b_start + i * 6.0
		var b_pos := Vector3(offset, size.y * 0.42, 0) if along_x else Vector3(0, size.y * 0.42, offset)
		var b_size := Vector3(1.1, size.y * 0.84, size.z + 1.2) if along_x else Vector3(size.x + 1.2, size.y * 0.84, 1.1)
		_add_box(wall, "Buttress_%d" % i, b_size, b_pos, _dark_stone_mat)

	var merlon_count := int(length / 2.6)
	var m_start := -length * 0.5 + 1.3
	for i: int in range(merlon_count):
		var offset := m_start + i * 2.6
		var m_pos := Vector3(offset, size.y + 0.85, 0) if along_x else Vector3(0, size.y + 0.85, offset)
		var m_size := Vector3(1.35, 1.35, size.z + 0.25) if along_x else Vector3(size.x + 0.25, 1.35, 1.35)
		_add_box(wall, "Merlon_%d" % i, m_size, m_pos, _dark_stone_mat)


func _build_gatehouse(parent: Node3D) -> void:
	var gate := Node3D.new()
	gate.name = "Gatehouse"
	gate.position = Vector3(0, 0, 38)
	parent.add_child(gate)

	_build_heavy_tower(gate, "GateTowerL", Vector3(-6.0, 0, 0), 3.4, 15.0, true)
	_build_heavy_tower(gate, "GateTowerR", Vector3(6.0, 0, 0), 3.4, 15.0, true)

	_add_box(gate, "GateUpper", Vector3(8.2, 5.4, 4.2), Vector3(0, 9.6, 0), _stone_mat)
	_add_box(gate, "GateArchLintel", Vector3(8.6, 0.9, 4.6), Vector3(0, 6.8, 0), _dark_stone_mat)
	_add_box(gate, "GatePierL", Vector3(1.4, 6.6, 4.2), Vector3(-3.8, 3.3, 0), _dark_stone_mat)
	_add_box(gate, "GatePierR", Vector3(1.4, 6.6, 4.2), Vector3(3.8, 3.3, 0), _dark_stone_mat)

	_add_box(gate, "PortcullisBeam", Vector3(6.2, 0.25, 0.25), Vector3(0, 5.6, 0), _iron_mat)
	for i: int in range(-3, 4):
		_add_box(gate, "PortcullisBar_%d" % (i + 3), Vector3(0.14, 1.8, 0.14), Vector3(i * 0.85, 6.0, 0), _iron_mat)

	_add_torch(gate, Vector3(-2.9, 3.6, -2.3))
	_add_torch(gate, Vector3(2.9, 3.6, -2.3))


func _build_keep(parent: Node3D) -> void:
	var keep := Node3D.new()
	keep.name = "GrandKeep"
	keep.position = Vector3(0, 0, -24.5)
	parent.add_child(keep)

	# Huge stepped Terrace (z = -17.5..-31.5, y = 2.2)
	_add_box(keep, "Terrace", Vector3(32.0, 2.2, 14.0), Vector3(0, 1.1, 0), _dark_stone_mat)
	_add_box(keep, "TerraceRim", Vector3(32.6, 0.4, 14.6), Vector3(0, 2.1, 0), _stone_mat)

	# Monumental Walkable Stone Stairs (z = -11.5..-17.5)
	var step_count := 10
	var step_height := 2.2 / float(step_count)
	var step_depth := 0.65
	for i: int in range(step_count):
		var h := (i + 1) * step_height
		var z := 7.0 + (step_count - i) * step_depth - step_depth * 0.5
		_add_box(keep, "Stair_%d" % i, Vector3(8.5, h, step_depth + 0.06), Vector3(0, h * 0.5, z), _stone_mat)

	_add_box(keep, "StairWallL", Vector3(0.9, 1.7, 6.8), Vector3(-4.7, 0.85, 10.2), _dark_stone_mat)
	_add_box(keep, "StairWallR", Vector3(0.9, 1.7, 6.8), Vector3(4.7, 0.85, 10.2), _dark_stone_mat)
	_add_box(keep, "NewelL", Vector3(1.2, 2.6, 1.2), Vector3(-4.7, 1.3, 13.6), _dark_stone_mat)
	_add_box(keep, "NewelR", Vector3(1.2, 2.6, 1.2), Vector3(4.7, 1.3, 13.6), _dark_stone_mat)

	# Massive Keep Facade at z = 0 (world z = -24.5) with 4.0m wide open doorway
	_add_box(keep, "KeepWallFrontL", Vector3(12.0, 18.0, 1.8), Vector3(-8.0, 11.2, 0), _stone_mat)
	_add_box(keep, "KeepWallFrontR", Vector3(12.0, 18.0, 1.8), Vector3(8.0, 11.2, 0), _stone_mat)
	_add_box(keep, "KeepWallFrontTop", Vector3(4.4, 13.0, 1.8), Vector3(0, 13.7, 0), _stone_mat)
	_add_box(keep, "KeepUpperCitadel", Vector3(14.0, 10.0, 10.0), Vector3(0, 25.0, -5.0), _dark_stone_mat)

	for bx: float in [-11.5, -6.0, 6.0, 11.5]:
		_add_box(keep, "KeepButtress_%d" % int(bx * 10), Vector3(1.3, 17.5, 1.8), Vector3(bx, 10.8, 1.0), _dark_stone_mat)

	var roof := CSGCylinder3D.new()
	roof.name = "KeepSpireRoof"
	roof.radius = 8.5; roof.height = 9.0; roof.cone = true; roof.sides = 8
	roof.use_collision = true; roof.material = _roof_mat; roof.position = Vector3(0, 34.5, -5.0)
	keep.add_child(roof)

	_add_box(keep, "DoorPillarL", Vector3(1.3, 5.4, 1.4), Vector3(-2.4, 4.9, 0.8), _dark_stone_mat)
	_add_box(keep, "DoorPillarR", Vector3(1.3, 5.4, 1.4), Vector3(2.4, 4.9, 0.8), _dark_stone_mat)
	_add_box(keep, "DoorLintel", Vector3(6.4, 1.4, 1.5), Vector3(0, 7.8, 0.8), _dark_stone_mat)

	_add_box(keep, "BannerL", Vector3(1.8, 7.0, 0.12), Vector3(-8.5, 9.5, 1.05), _banner_mat)
	_add_box(keep, "BannerR", Vector3(1.8, 7.0, 0.12), Vector3(8.5, 9.5, 1.05), _banner_mat)

	_add_torch(keep, Vector3(-3.4, 4.8, 1.2))
	_add_torch(keep, Vector3(3.4, 4.8, 1.2))
	_add_torch(keep, Vector3(-4.7, 2.8, 13.6))
	_add_torch(keep, Vector3(4.7, 2.8, 13.6))


func _build_central_brazier(parent: Node3D, pos: Vector3) -> void:
	var shrine := Node3D.new()
	shrine.name = "CentralBrazier"
	shrine.position = pos
	parent.add_child(shrine)

	_add_cylinder(shrine, "StepBase", 2.8, 0.45, Vector3(0, 0.225, 0), _dark_stone_mat)
	_add_cylinder(shrine, "Pedestal", 1.2, 1.3, Vector3(0, 0.85, 0), _stone_mat)
	_add_cylinder(shrine, "IronBowl", 1.45, 0.45, Vector3(0, 1.65, 0), _iron_mat)
	_add_torch(shrine, Vector3(0, 1.95, 0))


func _build_courtyard_props(parent: Node3D) -> void:
	# Heavy Stone Brazier Pillars flanking the causeway
	var pillar_z: Array[float] = [14.5, 9.0, -1.5]
	for z: float in pillar_z:
		for x_sign: int in [-1, 1]:
			var px: float = float(x_sign) * 4.2
			_add_box(parent, "WalkPillarBase_%d_%d" % [x_sign, int(z)], Vector3(1.15, 0.6, 1.15), Vector3(px, 0.3, z), _dark_stone_mat)
			_add_box(parent, "WalkPillar_%d_%d" % [x_sign, int(z)], Vector3(0.82, 2.8, 0.82), Vector3(px, 1.6, z), _stone_mat)
			_add_box(parent, "WalkPillarCap_%d_%d" % [x_sign, int(z)], Vector3(1.10, 0.35, 1.10), Vector3(px, 3.1, z), _dark_stone_mat)
			_add_torch(parent, Vector3(px, 3.4, z))

	# Heavy Wooden Crates & Iron-Banded Barrels
	var crate_positions: Array[Vector3] = [
		Vector3(-17, 0.65, 11),
		Vector3(-15.9, 0.55, 12.4),
		Vector3(-17.1, 1.80, 11.2),
		Vector3(17, 0.65, -5),
		Vector3(18.2, 0.55, -3.7),
	]
	for i: int in range(crate_positions.size()):
		var s: float = 1.25 if i % 2 == 0 else 1.0
		_add_box(parent, "Crate_%d" % i, Vector3(s, s, s), crate_positions[i], _wood_mat)

	var barrel_positions: Array[Vector3] = [
		Vector3(-14.8, 0.0, 10.4),
		Vector3(15.8, 0.0, -6.2),
		Vector3(17.1, 0.0, -6.7),
	]
	for pos: Vector3 in barrel_positions:
		_add_glb_prop(parent, "res://assets/models/dungeon/Barrel.glb", pos, Vector3.ONE, 0.0)

	# Sculpted Equestrian Statues flanking the Courtyard
	_add_glb_prop(parent, "res://assets/models/dungeon/Statue_Horse.glb", Vector3(-12.5, 0.0, 4.0), Vector3.ONE * 1.15, 90.0)
	_add_glb_prop(parent, "res://assets/models/dungeon/Statue_Horse.glb", Vector3(12.5, 0.0, 4.0), Vector3.ONE * 1.15, -90.0)


func _add_glb_prop(parent: Node3D, path: String, pos: Vector3, sc: Vector3, rot_y_deg: float) -> void:
	if not ResourceLoader.exists(path):
		return
	var packed := load(path) as PackedScene
	if not packed:
		return
	var inst := packed.instantiate()
	inst.position = pos
	inst.scale = sc
	inst.rotation_degrees.y = rot_y_deg
	parent.add_child(inst)


func _add_torch(parent: Node3D, pos: Vector3) -> void:
	var torch := Node3D.new()
	torch.position = pos
	parent.add_child(torch)

	_add_cylinder(torch, "Handle", 0.10, 0.55, Vector3(0, -0.15, 0), _iron_mat, false)

	var flame := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.20
	sphere.height = 0.42
	flame.mesh = sphere
	flame.material_override = _torch_flame_mat
	flame.position = Vector3(0, 0.22, 0)
	torch.add_child(flame)

	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.56, 0.20)
	light.light_energy = 3.2
	light.omni_range = 14.0
	light.omni_attenuation = 1.35
	light.position = Vector3(0, 0.4, 0)
	torch.add_child(light)
	_torch_lights.append(light)


func _add_box(parent: Node3D, box_name: String, size: Vector3, pos: Vector3, mat: Material, collision: bool = true) -> CSGBox3D:
	var box := CSGBox3D.new()
	box.name = box_name
	box.size = size
	box.position = pos
	box.material = mat
	box.use_collision = collision
	parent.add_child(box)
	return box


func _add_cylinder(parent: Node3D, cyl_name: String, radius: float, height: float, pos: Vector3, mat: Material, collision: bool = true) -> CSGCylinder3D:
	var cyl := CSGCylinder3D.new()
	cyl.name = cyl_name
	cyl.radius = radius
	cyl.height = height
	cyl.sides = 16
	cyl.position = pos
	cyl.material = mat
	cyl.use_collision = collision
	parent.add_child(cyl)
	return cyl


func _build_merchant_stall(parent: Node3D, pos: Vector3) -> void:
	var stall := Node3D.new()
	stall.name = "MerchantStall"
	stall.position = pos
	parent.add_child(stall)

	_add_box(stall, "Counter", Vector3(2.8, 1.0, 1.1), Vector3(0, 0.5, 0), _wood_mat)
	_add_box(stall, "PostL", Vector3(0.2, 2.8, 0.2), Vector3(-1.3, 1.4, -0.45), _wood_mat)
	_add_box(stall, "PostR", Vector3(0.2, 2.8, 0.2), Vector3(1.3, 1.4, -0.45), _wood_mat)
	_add_box(stall, "Awning", Vector3(3.2, 0.16, 1.8), Vector3(0, 2.85, 0.1), _banner_mat)
	_add_torch(stall, Vector3(1.2, 1.25, 0.3))


func _build_dungeon_wing(parent: Node3D, center: Vector3) -> void:
	var dg := Node3D.new()
	dg.name = "UnderkeepDungeon"
	dg.position = center
	parent.add_child(dg)

	# 28x48m Underkeep Hall (z = -24.5..-72.5 at y = 2.2)
	_add_box(dg, "Floor", Vector3(28, 0.5, 48), Vector3(0, -0.25, 0), _cobble_mat)
	_add_box(dg, "Ceiling", Vector3(30, 0.8, 50), Vector3(0, 9.6, 0), _dark_stone_mat)
	# North Wall has a 4.0m central doorway into the Throne Room (z = -24)
	_add_box(dg, "WallNL", Vector3(12.0, 9.6, 1.8), Vector3(-8.0, 4.8, -24), _stone_mat)
	_add_box(dg, "WallNR", Vector3(12.0, 9.6, 1.8), Vector3(8.0, 4.8, -24), _stone_mat)
	_add_box(dg, "WallNTop", Vector3(4.4, 4.6, 1.8), Vector3(0, 7.3, -24), _stone_mat)
	_add_box(dg, "WallW", Vector3(1.8, 9.6, 48), Vector3(-14, 4.8, 0), _stone_mat)
	_add_box(dg, "WallE", Vector3(1.8, 9.6, 48), Vector3(14, 4.8, 0), _stone_mat)

	for cz: float in [-14.0, 0.0, 14.0]:
		for sx: int in [-1, 1]:
			var px := float(sx) * 9.0
			_add_glb_prop(dg, "res://assets/models/dungeon/Column.glb", Vector3(px, 0.0, cz), Vector3(1.1, 2.5, 1.1), 0.0)
			_add_torch(dg, Vector3(px - float(sx) * 1.0, 3.2, cz))
	_add_glb_prop(dg, "res://assets/models/dungeon/Table_Big.glb", Vector3(-10.5, 0.0, 5.0), Vector3.ONE, 0.0)
	_add_glb_prop(dg, "res://assets/models/dungeon/Chair.glb", Vector3(-9.2, 0.0, 5.0), Vector3.ONE, -90.0)
	_add_glb_prop(dg, "res://assets/models/dungeon/Skull.glb", Vector3(-10.5, 0.85, 5.0), Vector3.ONE, 25.0)
	_add_glb_prop(dg, "res://assets/models/dungeon/Sword_WallMount.glb", Vector3(12.9, 2.6, 0.0), Vector3.ONE, -90.0)


func _build_throne_room(parent: Node3D, center: Vector3) -> void:
	var tr := Node3D.new()
	tr.name = "ThroneRoom"
	tr.position = center
	parent.add_child(tr)

	# Massive 34x46m Grand Throne Room (z = -72.5..-118.5 at y = 2.2)
	_add_box(tr, "Floor", Vector3(34, 0.5, 46), Vector3(0, -0.25, 0), _cobble_mat)
	_add_box(tr, "Ceiling", Vector3(36, 0.8, 48), Vector3(0, 12.6, 0), _dark_stone_mat)
	_add_box(tr, "Carpet", Vector3(5.0, 0.06, 38), Vector3(0, 0.03, 1), _banner_mat, false)

	_add_box(tr, "WallN", Vector3(34, 12.6, 1.8), Vector3(0, 6.3, -23), _stone_mat)
	_add_box(tr, "WallW", Vector3(1.8, 12.6, 46), Vector3(-17, 6.3, 0), _stone_mat)
	_add_box(tr, "WallE", Vector3(1.8, 12.6, 46), Vector3(17, 6.3, 0), _stone_mat)

	for pz: float in [14.0, 2.0, -10.0]:
		for sx: int in [-1, 1]:
			var px := float(sx) * 9.5
			_add_glb_prop(tr, "res://assets/models/dungeon/Column.glb", Vector3(px, 0.0, pz), Vector3(1.2, 3.2, 1.2), 0.0)
			_add_torch(tr, Vector3(px - float(sx) * 1.1, 3.8, pz))

	_add_box(tr, "DaisStep1", Vector3(12.0, 0.5, 8.0), Vector3(0, 0.25, -17.5), _dark_stone_mat)
	_add_box(tr, "DaisStep2", Vector3(8.5, 0.5, 5.5), Vector3(0, 0.75, -18.0), _stone_mat)
	_add_box(tr, "ThroneSeat", Vector3(2.4, 1.2, 2.0), Vector3(0, 1.6, -19.2), _iron_mat)
	_add_box(tr, "ThroneBack", Vector3(2.6, 4.2, 0.45), Vector3(0, 3.2, -20.0), _iron_mat)
	_add_glb_prop(tr, "res://assets/models/dungeon/Statue_Horse.glb", Vector3(-7.5, 0.0, -17.5), Vector3.ONE * 1.2, 35.0)
	_add_glb_prop(tr, "res://assets/models/dungeon/Statue_Horse.glb", Vector3(7.5, 0.0, -17.5), Vector3.ONE * 1.2, -35.0)
	_add_torch(tr, Vector3(-2.8, 2.8, -19.0))
	_add_torch(tr, Vector3(2.8, 2.8, -19.0))


func _build_ambient_embers(parent: Node3D, pos: Vector3, extents: Vector3) -> void:
	var embers := CPUParticles3D.new()
	embers.name = "AmbientEmbers"
	embers.position = pos
	embers.amount = 36
	embers.lifetime = 4.2
	embers.preprocess = 2.0
	embers.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	embers.emission_box_extents = extents
	embers.direction = Vector3(0, 1, 0)
	embers.spread = 25.0
	embers.gravity = Vector3(0, 0.25, 0)
	embers.initial_velocity_min = 0.35
	embers.initial_velocity_max = 0.85

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.62, 0.18, 0.85)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var sph := SphereMesh.new()
	sph.radius = 0.045; sph.height = 0.09
	sph.material = mat
	embers.mesh = sph
	parent.add_child(embers)


func _build_outer_world(parent: Node3D) -> void:
	var outer := Node3D.new()
	outer.name = "OuterWorld"
	parent.add_child(outer)

	# Southern Siege Road leading out of the Gatehouse (z = +40 to +210)
	_add_box(outer, "SiegeRoad", Vector3(7.5, 0.14, 170.0), Vector3(0, -0.02, 125.0), _cobble_mat)
	for rz: float in [48.0, 68.0, 88.0, 108.0, 128.0, 148.0, 168.0, 188.0]:
		for sx: int in [-1, 1]:
			_add_box(outer, "RoadPillar_%d_%d" % [sx, int(rz)], Vector3(0.8, 2.6, 0.8), Vector3(float(sx) * 5.0, 1.3, rz), _dark_stone_mat)
			_add_torch(outer, Vector3(float(sx) * 5.0, 2.8, rz))

	# Goblin Siege Camp flanking the Road around z = +112
	_build_siege_camp(outer, Vector3(-15, 0, 112))
	_build_siege_camp(outer, Vector3(15, 0, 112))

	# East Ruined Watchtower (x = +82, z = +55)
	_build_heavy_tower(outer, "EastWatchtower", Vector3(82, 0, 55), 4.6, 14.0, false)
	_add_box(outer, "EastRuinedWall", Vector3(16.0, 3.6, 2.0), Vector3(72, 1.8, 55), _stone_mat)
	_add_torch(outer, Vector3(77, 2.4, 55))

	# West Ancient Shrine (x = -82, z = +58)
	_add_box(outer, "ShrineBase", Vector3(14.0, 0.6, 14.0), Vector3(-82, 0.3, 58), _dark_stone_mat)
	for sx: int in [-1, 1]:
		for sz: int in [-1, 1]:
			_add_glb_prop(outer, "res://assets/models/dungeon/Column.glb", Vector3(-82 + float(sx) * 4.8, 0.6, 58 + float(sz) * 4.8), Vector3(1.1, 2.0, 1.1), 0.0)
	_add_glb_prop(outer, "res://assets/models/dungeon/Statue_Horse.glb", Vector3(-82, 0.6, 58), Vector3.ONE * 1.3, 90.0)
	_add_torch(outer, Vector3(-77, 2.4, 58))

	# Far South-West & South-East Outposts
	_build_heavy_tower(outer, "SWOutpost", Vector3(-105, 0, 145), 4.5, 12.0, true)
	_build_heavy_tower(outer, "SEOutpost", Vector3(105, 0, 142), 4.5, 12.0, true)

	# Outer Guard Village / Hamlet (x = -56, z = +92)
	_build_house(outer, "VillageHouse1", Vector3(-56, 0, 86), 0.0)
	_build_house(outer, "VillageHouse2", Vector3(-66, 0, 96), 90.0)
	_build_house(outer, "VillageHouse3", Vector3(-46, 0, 98), -90.0)
	_build_central_brazier(outer, Vector3(-56, 0, 96))

	# Siege Supply Depot & Stables (x = +58, z = +94)
	_build_house(outer, "SupplyBarn", Vector3(58, 0, 90), 0.0)
	_build_house(outer, "GuardHouse", Vector3(68, 0, 98), -90.0)
	_add_box(outer, "SupplyFence", Vector3(14.0, 1.4, 0.5), Vector3(58, 0.7, 102), _wood_mat)

	# Northern Crypt / Mausoleum (x = -68, z = -18)
	_build_house(outer, "NorthernCrypt", Vector3(-68, 0, -18), 0.0)
	for sx: int in [-1, 1]:
		_add_glb_prop(outer, "res://assets/models/dungeon/Column.glb", Vector3(-68 + float(sx) * 4.0, 0, -11), Vector3(1.0, 1.8, 1.0), 0.0)
		_add_torch(outer, Vector3(-68 + float(sx) * 4.0, 2.6, -11))

	# Dark Medieval Forest & Boulders across the 800x800 Valley
	var trunk_mat := _wood_mat
	var leaf_mat := StandardMaterial3D.new()
	leaf_mat.albedo_color = Color(0.08, 0.16, 0.09)
	leaf_mat.roughness = 0.95

	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for i: int in range(230):
		var tx := rng.randf_range(-340.0, 340.0)
		var tz := rng.randf_range(-240.0, 340.0)
		if absf(tx) < 48.0 and tz < 44.0:
			continue
		if absf(tx) < 14.0 and tz >= 36.0:
			continue
		if Vector2(absf(tx) - 15.0, tz - 112.0).length() < 16.0:
			continue
		if Vector2(tx - 82.0, tz - 55.0).length() < 16.0:
			continue
		if Vector2(tx - (-82.0), tz - 58.0).length() < 16.0:
			continue
		if Vector2(tx - (-105.0), tz - 145.0).length() < 14.0 or Vector2(tx - 105.0, tz - 142.0).length() < 14.0:
			continue
		if Vector2(tx - (-56.0), tz - 94.0).length() < 20.0 or Vector2(tx - 58.0, tz - 94.0).length() < 18.0:
			continue
		if Vector2(tx - (-68.0), tz - (-18.0)).length() < 16.0:
			continue
		_build_pine_tree(outer, "Tree_%d" % i, Vector3(tx, 0, tz), rng.randf_range(0.85, 1.55), trunk_mat, leaf_mat)

		if i % 3 == 0:
			var r_size := rng.randf_range(1.2, 2.8)
			_add_box(outer, "Boulder_%d" % i, Vector3(r_size, r_size * 0.65, r_size * 0.9), Vector3(tx + 2.5, r_size * 0.28, tz - 1.8), _dark_stone_mat)


func _build_siege_camp(parent: Node3D, pos: Vector3) -> void:
	var camp := Node3D.new()
	camp.name = "GoblinSiegeCamp"
	camp.position = pos
	parent.add_child(camp)

	# Bonfire & Logs
	_add_cylinder(camp, "FirePit", 1.5, 0.3, Vector3(0, 0.15, 0), _dark_stone_mat)
	_add_torch(camp, Vector3(0, 0.6, 0))
	# Two Tents / Awnings & Barricades
	_add_box(camp, "Tent1", Vector3(4.5, 2.6, 3.8), Vector3(-5.0, 1.3, -2.0), _banner_mat)
	_add_box(camp, "Tent2", Vector3(4.5, 2.6, 3.8), Vector3(4.5, 1.3, 3.0), _wood_mat)
	_add_box(camp, "Barricade", Vector3(6.5, 1.2, 0.6), Vector3(0, 0.6, -6.5), _wood_mat)
	_add_glb_prop(camp, "res://assets/models/dungeon/Barrel.glb", Vector3(-2.5, 0, 2.5), Vector3.ONE, 0.0)
	_add_glb_prop(camp, "res://assets/models/dungeon/Table_Big.glb", Vector3(2.5, 0, -2.5), Vector3.ONE, 30.0)


func _build_pine_tree(parent: Node3D, tname: String, pos: Vector3, sc: float, trunk_mat: Material, leaf_mat: Material) -> void:
	var tree := Node3D.new()
	tree.name = tname
	tree.position = pos
	tree.scale = Vector3.ONE * sc
	parent.add_child(tree)

	_add_cylinder(tree, "Trunk", 0.35, 3.2, Vector3(0, 1.6, 0), trunk_mat)
	for tier: int in range(3):
		var cone := CSGCylinder3D.new()
		cone.cone = true
		cone.sides = 8
		cone.radius = 2.4 - float(tier) * 0.55
		cone.height = 3.2 - float(tier) * 0.4
		cone.material = leaf_mat
		cone.position = Vector3(0, 3.6 + float(tier) * 1.7, 0)
		tree.add_child(cone)


func _build_courtyard_buildings(parent: Node3D) -> void:
	# West Courtyard Barracks & East Courtyard Armory
	_build_house(parent, "CourtyardBarracks", Vector3(-25, 0, 8), 90.0)
	_build_house(parent, "CourtyardArmory", Vector3(25, 0, 8), -90.0)
	_add_glb_prop(parent, "res://assets/models/dungeon/Table_Big.glb", Vector3(-25, 0, 8), Vector3.ONE, 0.0)
	_add_glb_prop(parent, "res://assets/models/dungeon/Sword_WallMount.glb", Vector3(25, 2.2, 8), Vector3.ONE, -90.0)


func _build_house(parent: Node3D, hname: String, pos: Vector3, rot_y: float) -> void:
	var h := Node3D.new()
	h.name = hname
	h.position = pos
	h.rotation_degrees.y = rot_y
	parent.add_child(h)

	_add_box(h, "Floor", Vector3(9.0, 0.3, 9.0), Vector3(0, 0.15, 0), _cobble_mat)
	_add_box(h, "WallN", Vector3(9.0, 4.4, 0.6), Vector3(0, 2.2, -4.2), _stone_mat)
	_add_box(h, "WallW", Vector3(0.6, 4.4, 9.0), Vector3(-4.2, 2.2, 0), _stone_mat)
	_add_box(h, "WallE", Vector3(0.6, 4.4, 9.0), Vector3(4.2, 2.2, 0), _stone_mat)
	# Front wall with 2.6m open doorway
	_add_box(h, "WallSL", Vector3(3.2, 4.4, 0.6), Vector3(-2.9, 2.2, 4.2), _stone_mat)
	_add_box(h, "WallSR", Vector3(3.2, 4.4, 0.6), Vector3(2.9, 2.2, 4.2), _stone_mat)
	_add_box(h, "WallSTop", Vector3(2.8, 1.4, 0.6), Vector3(0, 3.7, 4.2), _stone_mat)

	# Pitched Roof
	var roof := CSGCylinder3D.new()
	roof.cone = true; roof.sides = 4; roof.radius = 6.8; roof.height = 3.2
	roof.rotation_degrees.y = 45.0; roof.position = Vector3(0, 5.9, 0)
	roof.material = _roof_mat; roof.use_collision = true
	h.add_child(roof)
	_add_torch(h, Vector3(-1.9, 2.6, 4.7))
	_add_torch(h, Vector3(1.9, 2.6, 4.7))


func _build_magical_castle_details(parent: Node3D) -> void:
	# Floating Hogwarts-style Enchanted Candles in Courtyard & Throne Room
	var candle_mat := StandardMaterial3D.new()
	candle_mat.albedo_color = Color(0.95, 0.92, 0.84)
	candle_mat.roughness = 0.6

	var locations: Array[Vector3] = [
		Vector3(-5.5, 4.4, 11.0), Vector3(5.5, 4.9, 11.0),
		Vector3(-6.0, 5.2, 2.0), Vector3(6.0, 4.6, 2.0),
		Vector3(-5.0, 5.0, -7.0), Vector3(5.0, 5.4, -7.0),
		Vector3(-4.0, 5.8, -92.0), Vector3(4.0, 6.2, -92.0),
		Vector3(-4.5, 6.0, -100.0), Vector3(4.5, 5.6, -100.0),
	]
	for pos: Vector3 in locations:
		var holder := Node3D.new()
		holder.position = pos
		parent.add_child(holder)

		var body := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.055; cm.bottom_radius = 0.06; cm.height = 0.42
		cm.material = candle_mat
		body.mesh = cm
		holder.add_child(body)

		var flame := MeshInstance3D.new()
		var fm := SphereMesh.new()
		fm.radius = 0.06; fm.height = 0.14
		fm.material = _torch_flame_mat
		flame.mesh = fm
		flame.position = Vector3(0, 0.27, 0)
		holder.add_child(flame)
		_floating_candles.append(holder)

	# House-style Colored Banners along Courtyard Walls
	var house_colors: Array[Color] = [
		Color(0.55, 0.12, 0.12), # Crimson
		Color(0.12, 0.36, 0.20), # Emerald
		Color(0.14, 0.22, 0.48), # Sapphire
		Color(0.58, 0.44, 0.12), # Gold
	]
	for i: int in range(4):
		var b_mat := StandardMaterial3D.new()
		b_mat.albedo_color = house_colors[i]
		b_mat.roughness = 0.85
		var bz := -12.0 + float(i) * 8.0
		_add_box(parent, "WallBannerL_%d" % i, Vector3(0.12, 3.6, 1.4), Vector3(-21.4, 4.6, bz), b_mat, false)
		_add_box(parent, "WallBannerR_%d" % i, Vector3(0.12, 3.6, 1.4), Vector3(21.4, 4.6, bz), b_mat, false)
