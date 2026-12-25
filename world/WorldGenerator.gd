@tool
extends Node3D
class_name WorldGenerator

## Dense, deterministic 180m x 180m Open-World Roguelike Generator:
## - Main Hub Village + Blacksmith Forge + Tavern
## - 2 Secondary Hamlets (West & South-West)
## - 3 Raider Camps (East, South-East, North-East)
## - 2 Mini-Castles (Mid-West & Mid-East)
## - Grand Citadel Boss Arena (North) + Underground Crypt Dungeon
## - Winding River with Wooden Bridges + MultiMesh Forest, Boulders & Grass

signal world_generated(player_spawn: Vector3, goblin_spawns: Array[Vector3], boss_spawn: Vector3)

@export var world_seed: int = 1337
@export var map_size: float = 180.0
@export var tree_count: int = 320
@export var auto_generate_on_ready: bool = true
@export var spawn_ai_on_ready: bool = true
@export var editor_regenerate: bool = false:
	set(value):
		if value and Engine.is_editor_hint():
			generate_world()
		editor_regenerate = false

@export var asset_config: WorldAssetConfig
@export var factory_path: NodePath

@export_group("Modular .GLB Asset Overrides")
@export var castle_keep_scene: PackedScene
@export var castle_wall_scene: PackedScene
@export var castle_tower_scene: PackedScene
@export var village_house_scene: PackedScene
@export var goblin_tent_scene: PackedScene
@export var pine_tree_scene: PackedScene
@export var rock_boulder_scene: PackedScene

const GRID_SUBDIVS := 120
const VILLAGE_POS := Vector2(0.0, 52.0)
const CASTLE_POS := Vector2(0.0, -64.0)
const CAMP_E_POS := Vector2(58.0, 20.0)
const CAMP_SE_POS := Vector2(52.0, 58.0)
const CAMP_NE_POS := Vector2(56.0, -32.0)
const HAMLET_W_POS := Vector2(-58.0, 28.0)
const HAMLET_SW_POS := Vector2(-52.0, 62.0)
const FORT_W_POS := Vector2(-54.0, -22.0)
const FORT_E_POS := Vector2(30.0, -10.0)
const CRYPT_POS := Vector2(-24.0, -40.0)

var _noise: FastNoiseLite
var _rng: RandomNumberGenerator
var _factory: ProceduralBuildingFactory
var _generated_root: Node3D
var _enemy_spawn_points: Array[Vector3] = []


func _ready() -> void:
	if Engine.is_editor_hint():
		if get_node_or_null("GeneratedWorld") == null:
			generate_world()
	elif auto_generate_on_ready:
		generate_world()


func generate_world() -> void:
	_clear_world()
	_init_tools()
	_enemy_spawn_points.clear()

	_generated_root = Node3D.new()
	_generated_root.name = "GeneratedWorld"
	add_child(_generated_root)

	_build_terrain()
	_build_river_and_bridges()
	var player_spawn := _build_village()
	_build_secondary_hamlets()
	_build_raider_camps()
	_build_mini_castles()
	_build_underground_crypt()
	var boss_spawn := _build_grand_citadel()
	_build_wilderness()

	var nav := get_parent() as NavigationRegion3D
	if nav and not Engine.is_editor_hint():
		nav.bake_navigation_mesh(false)

	if not Engine.is_editor_hint() and spawn_ai_on_ready:
		_spawn_enemies_and_boss(boss_spawn)

	emit_signal("world_generated", player_spawn, _enemy_spawn_points, boss_spawn)


func _clear_world() -> void:
	var old := get_node_or_null("GeneratedWorld")
	if old:
		remove_child(old)
		old.queue_free()


func _init_tools() -> void:
	_rng = RandomNumberGenerator.new()
	_rng.seed = world_seed
	_noise = FastNoiseLite.new()
	_noise.seed = world_seed
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 0.018
	_noise.fractal_octaves = 4

	if factory_path != NodePath("") and has_node(factory_path):
		_factory = get_node(factory_path) as ProceduralBuildingFactory
	if not _factory:
		_factory = get_node_or_null("ProceduralBuildingFactory") as ProceduralBuildingFactory
	if not _factory:
		_factory = ProceduralBuildingFactory.new()
		_factory.name = "ProceduralBuildingFactory"
		add_child(_factory)

	if asset_config:
		if asset_config.realistic_castle_wall: _factory.castle_wall_scene = asset_config.realistic_castle_wall
		if asset_config.realistic_castle_tower: _factory.castle_tower_scene = asset_config.realistic_castle_tower
		if asset_config.realistic_village_house: _factory.village_house_scene = asset_config.realistic_village_house
		if asset_config.realistic_pine_tree: _factory.pine_tree_scene = asset_config.realistic_pine_tree
		if asset_config.realistic_boulder: _factory.rock_boulder_scene = asset_config.realistic_boulder

	if castle_keep_scene: _factory.castle_keep_scene = castle_keep_scene
	if castle_wall_scene: _factory.castle_wall_scene = castle_wall_scene
	if castle_tower_scene: _factory.castle_tower_scene = castle_tower_scene
	if village_house_scene: _factory.village_house_scene = village_house_scene
	if goblin_tent_scene: _factory.goblin_tent_scene = goblin_tent_scene
	if pine_tree_scene: _factory.pine_tree_scene = pine_tree_scene
	if rock_boulder_scene: _factory.rock_boulder_scene = rock_boulder_scene


func get_height_at(x: float, z: float) -> float:
	var p := Vector2(x, z)
	var h := _noise.get_noise_2d(x, z) * 3.8 + 1.2

	# Winding river bed around z = 14 + sin(x * 0.05) * 6.0
	var river_z := 14.0 + sin(x * 0.05) * 6.0
	var d_river := absf(z - river_z)
	if d_river < 5.0:
		h -= (1.0 - smoothstep(1.5, 5.0, d_river)) * 2.2

	# Flatten POIs
	h = lerpf(h, 0.0, _smooth_falloff(p.distance_to(VILLAGE_POS), 18.0, 26.0))
	h = lerpf(h, 1.0, _smooth_falloff(p.distance_to(CAMP_E_POS), 13.0, 20.0))
	h = lerpf(h, 0.5, _smooth_falloff(p.distance_to(CAMP_SE_POS), 12.0, 19.0))
	h = lerpf(h, 2.0, _smooth_falloff(p.distance_to(CAMP_NE_POS), 12.0, 19.0))
	h = lerpf(h, 1.0, _smooth_falloff(p.distance_to(HAMLET_W_POS), 13.0, 20.0))
	h = lerpf(h, 0.5, _smooth_falloff(p.distance_to(HAMLET_SW_POS), 12.0, 19.0))
	h = lerpf(h, 3.0, _smooth_falloff(p.distance_to(FORT_W_POS), 13.0, 20.0))
	h = lerpf(h, 3.0, _smooth_falloff(p.distance_to(FORT_E_POS), 12.0, 19.0))

	# Grand Citadel Plateau (y = 10.0)
	var box_c := maxf(absf(x - CASTLE_POS.x), absf(z - CASTLE_POS.y))
	h = lerpf(h, 10.0, _smooth_falloff(box_c, 20.0, 30.0))

	# Village -> Castle Ramp (0 -> 10)
	var d_castle_road := _dist_to_segment(p, VILLAGE_POS, Vector2(0.0, -44.0))
	if d_castle_road < 8.5 and z <= VILLAGE_POS.y and z >= -46.0:
		var t_cas := clampf((VILLAGE_POS.y - z) / (VILLAGE_POS.y - (-44.0)), 0.0, 1.0)
		var ramp_h := lerpf(0.0, 10.0, smoothstep(0.18, 0.92, t_cas))
		h = lerpf(h, ramp_h, _smooth_falloff(d_castle_road, 3.5, 8.5))

	# Village -> East Camp Road
	var d_camp_road := _dist_to_segment(p, VILLAGE_POS, CAMP_E_POS)
	if d_camp_road < 7.0:
		var t_c := clampf(x / CAMP_E_POS.x, 0.0, 1.0)
		h = lerpf(h, lerpf(0.0, 1.0, t_c), _smooth_falloff(d_camp_road, 2.8, 7.0))

	return h


func _smooth_falloff(dist: float, inner_r: float, outer_r: float) -> float:
	if dist <= inner_r: return 1.0
	if dist >= outer_r: return 0.0
	return 1.0 - smoothstep(inner_r, outer_r, dist)


func _dist_to_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var lsq := ab.length_squared()
	if lsq < 0.0001: return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / lsq, 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _build_terrain() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := map_size * 0.5
	var step := map_size / float(GRID_SUBDIVS)
	var vpr := GRID_SUBDIVS + 1
	var heights := PackedFloat32Array()
	heights.resize(vpr * vpr)

	for gz: int in range(vpr):
		for gx: int in range(vpr):
			heights[gz * vpr + gx] = get_height_at(-half + float(gx) * step, -half + float(gz) * step)

	for gz: int in range(GRID_SUBDIVS):
		for gx: int in range(GRID_SUBDIVS):
			var i0 := gz * vpr + gx; var i1 := i0 + 1; var i2 := i0 + vpr; var i3 := i2 + 1
			var x0 := -half + float(gx) * step; var x1 := x0 + step
			var z0 := -half + float(gz) * step; var z1 := z0 + step
			var v0 := Vector3(x0, heights[i0], z0); var v1 := Vector3(x1, heights[i1], z0)
			var v2 := Vector3(x0, heights[i2], z1); var v3 := Vector3(x1, heights[i3], z1)
			_add_tri(st, v0, v1, v2)
			_add_tri(st, v1, v3, v2)

	st.generate_normals()
	var arr_mesh := st.commit()
	var shader_path := "res://world/terrain_realistic.gdshader"
	var mat: Material
	if ResourceLoader.exists(shader_path):
		var sm := ShaderMaterial.new(); sm.shader = load(shader_path); mat = sm
	else:
		var std := StandardMaterial3D.new(); std.vertex_color_use_as_albedo = true; mat = std

	var mi := MeshInstance3D.new(); mi.name = "TerrainMesh"; mi.mesh = arr_mesh; mi.material_override = mat
	_generated_root.add_child(mi)
	var sb := StaticBody3D.new(); sb.name = "TerrainCollision"
	var cs := CollisionShape3D.new(); cs.shape = arr_mesh.create_trimesh_shape()
	sb.add_child(cs); _generated_root.add_child(sb)


func _add_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	for v: Vector3 in [a, b, c]:
		st.set_color(_terrain_mask_at(v.x, v.z))
		st.add_vertex(v)


func _terrain_mask_at(x: float, z: float) -> Color:
	var p := Vector2(x, z)
	var plaza := _smooth_falloff(p.distance_to(VILLAGE_POS), 12.0, 17.0)
	var road := maxf(_smooth_falloff(_dist_to_segment(p, VILLAGE_POS, Vector2(0.0, -44.0)), 2.5, 4.8),
		_smooth_falloff(_dist_to_segment(p, VILLAGE_POS, CAMP_E_POS), 2.3, 4.4))
	var camp := maxf(_smooth_falloff(p.distance_to(CAMP_E_POS), 11.0, 16.0),
		maxf(_smooth_falloff(p.distance_to(CAMP_SE_POS), 10.0, 15.0), _smooth_falloff(p.distance_to(CAMP_NE_POS), 10.0, 15.0)))
	return Color(road, camp, plaza, 1.0)


func _build_river_and_bridges() -> void:
	var water_mat := StandardMaterial3D.new()
	water_mat.albedo_color = Color(0.08, 0.22, 0.28, 0.85)
	water_mat.roughness = 0.12; water_mat.metallic = 0.25
	water_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	var water := MeshInstance3D.new()
	var pm := PlaneMesh.new(); pm.size = Vector2(map_size, 14.0); pm.material = water_mat
	water.mesh = pm; water.position = Vector3(0, -0.35, 14.0)
	_generated_root.add_child(water)

	# Wooden bridges crossing the river along main roads
	_generated_root.add_child(_factory.create_bridge(Vector3(0.0, 0.35, 14.0), 0.0, 12.0, 5.8))
	_generated_root.add_child(_factory.create_bridge(Vector3(44.0, 0.85, 12.5), -0.3, 11.0, 4.8))


func _build_village() -> Vector3:
	var v := Node3D.new(); v.name = "MainHubVillage"; _generated_root.add_child(v)
	v.add_child(_factory.create_well(Vector3(VILLAGE_POS.x, get_height_at(VILLAGE_POS.x, VILLAGE_POS.y), VILLAGE_POS.y)))

	var houses := [
		Vector2(-14, 42), Vector2(14, 42), Vector2(-17, 54),
		Vector2(17, 54), Vector2(-12, 65), Vector2(12, 65)
	]
	for hp: Vector2 in houses:
		var rot := atan2(VILLAGE_POS.x - hp.x, VILLAGE_POS.y - hp.y)
		v.add_child(_factory.create_village_house(Vector3(hp.x, get_height_at(hp.x, hp.y), hp.y), rot))

	v.add_child(_factory.create_forge(Vector3(8.5, get_height_at(8.5, 48.0), 48.0), -0.6))
	v.add_child(_factory.create_market_stall(Vector3(-8.0, get_height_at(-8.0, 50.0), 50.0), 0.5))
	v.add_child(_factory.create_market_stall(Vector3(0.0, get_height_at(0.0, 64.0), 64.0), PI))
	_place_glb(v, "res://assets/models/f16/glb/SM_F16_Cart_Two_Wheel_Hay_Loaded.glb", Vector3(-4.5, get_height_at(-4.5, 60.0), 60.0), Vector3.ONE, 35.0)
	_place_glb(v, "res://assets/models/f16/glb/SM_F16_Barrel_Oak_Hooped.glb", Vector3(-6.0, get_height_at(-6.0, 48.0), 48.0), Vector3.ONE, 0.0)
	_place_glb(v, "res://assets/models/f16/glb/SM_F16_Crate_Timber.glb", Vector3(-7.2, get_height_at(-7.2, 47.0), 47.0), Vector3.ONE, 25.0)
	_place_glb(v, "res://assets/models/f16/glb/SM_F16_Table_Set_Watch_Supper.glb", Vector3(4.5, get_height_at(4.5, 58.0), 58.0), Vector3.ONE, 15.0)
	_place_glb(v, "res://assets/models/f16/glb/SM_F16_Bush_Hazel.glb", Vector3(11.0, get_height_at(11.0, 46.0), 46.0), Vector3.ONE, 0.0)

	var sp := Vector3(0.0, get_height_at(0.0, 56.0) + 0.25, 56.0)
	var pm := Marker3D.new(); pm.name = "PlayerSpawnPoint"; pm.position = sp
	_generated_root.add_child(pm)
	return sp


func _build_secondary_hamlets() -> void:
	var h := Node3D.new(); h.name = "SecondaryHamlets"; _generated_root.add_child(h)
	for center: Vector2 in [HAMLET_W_POS, HAMLET_SW_POS]:
		h.add_child(_factory.create_watchtower(Vector3(center.x, get_height_at(center.x, center.y), center.y), 2.6, 8.5))
		h.add_child(_factory.create_village_house(Vector3(center.x - 6.0, get_height_at(center.x - 6.0, center.y + 5.0), center.y + 5.0), 0.4))
		h.add_child(_factory.create_loot_chest(Vector3(center.x + 4.5, get_height_at(center.x + 4.5, center.y + 2.0), center.y + 2.0)))
		_enemy_spawn_points.append(Vector3(center.x + 3.0, get_height_at(center.x + 3.0, center.y - 4.0) + 0.2, center.y - 4.0))
		_enemy_spawn_points.append(Vector3(center.x - 3.0, get_height_at(center.x - 3.0, center.y - 5.0) + 0.2, center.y - 5.0))


func _build_raider_camps() -> void:
	var c := Node3D.new(); c.name = "GoblinRaiderCamps"; _generated_root.add_child(c)
	var spawns_cont := Node3D.new(); spawns_cont.name = "GoblinSpawnPoints"; _generated_root.add_child(spawns_cont)
	var idx := 1
	for center: Vector2 in [CAMP_E_POS, CAMP_SE_POS, CAMP_NE_POS]:
		c.add_child(_factory.create_brazier(Vector3(center.x, get_height_at(center.x, center.y), center.y), true))
		for i: int in range(10):
			var a := float(i) * TAU / 10.0
			if absf(wrapf(a - PI, -PI, PI)) < 0.45:
				continue
			var px := center.x + cos(a) * 12.5; var pz := center.y + sin(a) * 12.5
			c.add_child(_factory.create_palisade_segment(Vector3(px, get_height_at(px, pz), pz), -a + PI * 0.5, 4.4))
		for i: int in range(4):
			var a := float(i) * TAU / 4.0 + 0.4
			var tx := center.x + cos(a) * 7.5; var tz := center.y + sin(a) * 7.5
			c.add_child(_factory.create_goblin_tent(Vector3(tx, get_height_at(tx, tz), tz), -a))
		c.add_child(_factory.create_loot_chest(Vector3(center.x + 3.5, get_height_at(center.x + 3.5, center.y + 3.5), center.y + 3.5)))
		_place_glb(c, "res://assets/models/dungeon/Skull.glb", Vector3(center.x - 4.0, get_height_at(center.x - 4.0, center.y), center.y), Vector3.ONE * 1.3, 0.0)
		_place_glb(c, "res://assets/models/dungeon/Barrel.glb", Vector3(center.x + 4.5, get_height_at(center.x + 4.5, center.y - 3.0), center.y - 3.0), Vector3.ONE, 0.0)
		for s: int in range(3):
			var sa := float(s) * TAU / 3.0
			var sp := Vector3(center.x + cos(sa) * 5.5, get_height_at(center.x + cos(sa) * 5.5, center.y + sin(sa) * 5.5) + 0.2, center.y + sin(sa) * 5.5)
			_enemy_spawn_points.append(sp)
			var m := Marker3D.new(); m.name = "GoblinSpawn_%d" % idx; m.position = sp; spawns_cont.add_child(m)
			idx += 1


func _build_mini_castles() -> void:
	var mc := Node3D.new(); mc.name = "MiniCastles"; _generated_root.add_child(mc)
	for center: Vector2 in [FORT_W_POS, FORT_E_POS]:
		var cy := get_height_at(center.x, center.y)
		mc.add_child(_factory.create_watchtower(Vector3(center.x - 6.0, cy, center.y - 6.0), 2.8, 10.0))
		mc.add_child(_factory.create_watchtower(Vector3(center.x + 6.0, cy, center.y + 6.0), 2.8, 10.0))
		mc.add_child(_factory.create_wall_segment(Vector3(center.x, cy, center.y - 6.0), Vector3(10.0, 5.5, 1.6), true))
		mc.add_child(_factory.create_wall_segment(Vector3(center.x - 6.0, cy, center.y), Vector3(1.6, 5.5, 10.0), false))
		mc.add_child(_factory.create_loot_chest(Vector3(center.x, cy, center.y)))
		_enemy_spawn_points.append(Vector3(center.x + 2.5, cy + 0.2, center.y + 2.0))
		_enemy_spawn_points.append(Vector3(center.x - 2.5, cy + 0.2, center.y - 2.0))


func _build_underground_crypt() -> void:
	var cr := Node3D.new(); cr.name = "UndergroundCrypt"; _generated_root.add_child(cr)
	var cy := get_height_at(CRYPT_POS.x, CRYPT_POS.y)
	cr.add_child(_factory.create_obelisk(Vector3(CRYPT_POS.x - 3.5, cy, CRYPT_POS.y + 3.5)))
	cr.add_child(_factory.create_obelisk(Vector3(CRYPT_POS.x + 3.5, cy, CRYPT_POS.y + 3.5)))
	cr.add_child(_factory.create_brazier(Vector3(CRYPT_POS.x, cy, CRYPT_POS.y), true))
	cr.add_child(_factory.create_loot_chest(Vector3(CRYPT_POS.x, cy, CRYPT_POS.y - 4.0)))
	_place_glb(cr, "res://assets/models/dungeon/Column.glb", Vector3(CRYPT_POS.x - 5.5, cy, CRYPT_POS.y - 4.0), Vector3(1.0, 1.8, 1.0), 0.0)
	_place_glb(cr, "res://assets/models/dungeon/Column.glb", Vector3(CRYPT_POS.x + 5.5, cy, CRYPT_POS.y - 4.0), Vector3(1.0, 1.8, 1.0), 0.0)
	_place_glb(cr, "res://assets/models/dungeon/Skull.glb", Vector3(CRYPT_POS.x - 2.0, cy, CRYPT_POS.y - 3.5), Vector3.ONE * 1.4, 20.0)
	_enemy_spawn_points.append(Vector3(CRYPT_POS.x - 3.0, cy + 0.2, CRYPT_POS.y - 2.0))
	_enemy_spawn_points.append(Vector3(CRYPT_POS.x + 3.0, cy + 0.2, CRYPT_POS.y - 2.0))


func _build_grand_citadel() -> Vector3:
	var cit := Node3D.new(); cit.name = "GrandCitadel"; _generated_root.add_child(cit)
	var cy := 10.0; var cx := CASTLE_POS.x; var cz := CASTLE_POS.y
	for sx: int in [-1, 1]:
		for sz: int in [-1, 1]:
			cit.add_child(_factory.create_watchtower(Vector3(cx + float(sx) * 19.0, cy, cz + float(sz) * 19.0), 3.6, 14.0))
	cit.add_child(_factory.create_wall_segment(Vector3(cx, cy, cz - 19.0), Vector3(32.0, 8.0, 2.2), true))
	cit.add_child(_factory.create_wall_segment(Vector3(cx - 19.0, cy, cz), Vector3(2.2, 8.0, 32.0), false))
	cit.add_child(_factory.create_wall_segment(Vector3(cx + 19.0, cy, cz), Vector3(2.2, 8.0, 32.0), false))
	cit.add_child(_factory.create_wall_segment(Vector3(cx - 11.0, cy, cz + 19.0), Vector3(10.0, 8.0, 2.2), true))
	cit.add_child(_factory.create_wall_segment(Vector3(cx + 11.0, cy, cz + 19.0), Vector3(10.0, 8.0, 2.2), true))
	cit.add_child(_factory.create_watchtower(Vector3(cx - 4.5, cy, cz + 19.0), 2.4, 11.0))
	cit.add_child(_factory.create_watchtower(Vector3(cx + 4.5, cy, cz + 19.0), 2.4, 11.0))
	cit.add_child(_factory.create_watchtower(Vector3(cx, cy, cz - 10.0), 5.8, 18.0))
	cit.add_child(_factory.create_brazier(Vector3(cx - 5.5, cy, cz + 2.0), true))
	cit.add_child(_factory.create_brazier(Vector3(cx + 5.5, cy, cz + 2.0), true))
	cit.add_child(_factory.create_loot_chest(Vector3(cx - 12.0, cy, cz - 12.0)))
	cit.add_child(_factory.create_loot_chest(Vector3(cx + 12.0, cy, cz - 12.0)))
	_place_glb(cit, "res://assets/models/dungeon/Statue_Horse.glb", Vector3(cx - 7.5, cy, cz + 14.0), Vector3.ONE * 1.2, 45.0)
	_place_glb(cit, "res://assets/models/dungeon/Statue_Horse.glb", Vector3(cx + 7.5, cy, cz + 14.0), Vector3.ONE * 1.2, -45.0)
	_place_glb(cit, "res://assets/models/dungeon/Arch_Door.glb", Vector3(cx, cy, cz + 19.0), Vector3.ONE * 1.4, 0.0)
	_place_glb(cit, "res://assets/models/dungeon/Banner_wall.glb", Vector3(cx - 8.5, cy + 4.5, cz + 18.0), Vector3.ONE * 1.5, 0.0)
	_place_glb(cit, "res://assets/models/dungeon/Banner_wall.glb", Vector3(cx + 8.5, cy + 4.5, cz + 18.0), Vector3.ONE * 1.5, 0.0)
	_place_glb(cit, "res://assets/models/dungeon/Sword_WallMount.glb", Vector3(cx - 17.5, cy + 3.0, cz), Vector3.ONE * 1.3, 90.0)
	_place_glb(cit, "res://assets/models/dungeon/Sword_WallMount.glb", Vector3(cx + 17.5, cy + 3.0, cz), Vector3.ONE * 1.3, -90.0)

	var bp := Vector3(cx, cy + 0.25, cz + 2.0)
	var bm := Marker3D.new(); bm.name = "BossSpawnPoint"; bm.position = bp; _generated_root.add_child(bm)
	return bp


func _build_wilderness() -> void:
	var wild := Node3D.new(); wild.name = "Wilderness"; _generated_root.add_child(wild)
	var tree_mm := MultiMesh.new(); tree_mm.transform_format = MultiMesh.TRANSFORM_3D; tree_mm.mesh = _factory.create_pine_tree_mesh()
	var rock_mm := MultiMesh.new(); rock_mm.transform_format = MultiMesh.TRANSFORM_3D; rock_mm.mesh = _factory.create_rock_mesh()
	var grass_mm := MultiMesh.new(); grass_mm.transform_format = MultiMesh.TRANSFORM_3D; grass_mm.mesh = _factory.create_grass_tuft_mesh()

	var t_xforms: Array[Transform3D] = []
	var r_xforms: Array[Transform3D] = []
	var g_xforms: Array[Transform3D] = []
	var half := map_size * 0.47
	var attempts := 0

	while t_xforms.size() < tree_count and attempts < tree_count * 6:
		attempts += 1
		var x := _rng.randf_range(-half, half); var z := _rng.randf_range(-half, half)
		if _is_excluded(x, z): continue
		var y := get_height_at(x, z); var sc := _rng.randf_range(0.75, 1.45)
		t_xforms.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * sc), Vector3(x, y - 0.1, z)))
		var sb := StaticBody3D.new(); var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new(); cyl.radius = 0.32 * sc; cyl.height = 2.8 * sc
		cs.shape = cyl; cs.position = Vector3(x, y + 1.4 * sc, z); sb.add_child(cs); wild.add_child(sb)

	for i: int in range(140):
		var x := _rng.randf_range(-half, half); var z := _rng.randf_range(-half, half)
		if _is_excluded(x, z): continue
		var sc := _rng.randf_range(0.5, 1.6)
		r_xforms.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(sc * 1.2, sc * 0.75, sc)), Vector3(x, get_height_at(x, z) + 0.1, z)))

	for i: int in range(200):
		var x := _rng.randf_range(-half, half); var z := _rng.randf_range(-half, half)
		if _is_excluded(x, z): continue
		g_xforms.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU), Vector3(x, get_height_at(x, z), z)))

	_commit_mm(wild, "ForestTreesMultiMesh", tree_mm, t_xforms)
	_commit_mm(wild, "BouldersMultiMesh", rock_mm, r_xforms)
	_commit_mm(wild, "GrassMultiMesh", grass_mm, g_xforms)


func _commit_mm(parent: Node3D, mname: String, mm: MultiMesh, xforms: Array[Transform3D]) -> void:
	mm.instance_count = xforms.size()
	for i: int in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new(); mmi.name = mname; mmi.multimesh = mm
	parent.add_child(mmi)


func _is_excluded(x: float, z: float) -> bool:
	var p := Vector2(x, z)
	for poi: Vector2 in [VILLAGE_POS, CAMP_E_POS, CAMP_SE_POS, CAMP_NE_POS, HAMLET_W_POS, HAMLET_SW_POS, FORT_W_POS, FORT_E_POS, CRYPT_POS]:
		if p.distance_to(poi) < 17.0: return true
	if absf(x - CASTLE_POS.x) < 25.0 and absf(z - CASTLE_POS.y) < 25.0: return true
	if absf(z - (14.0 + sin(x * 0.05) * 6.0)) < 6.0: return true
	if _dist_to_segment(p, VILLAGE_POS, Vector2(0.0, -44.0)) < 6.5: return true
	if _dist_to_segment(p, VILLAGE_POS, CAMP_E_POS) < 5.5: return true
	return false


func _place_glb(parent: Node3D, path: String, pos: Vector3, sc: Vector3, rot_y_deg: float) -> void:
	if not ResourceLoader.exists(path):
		return
	var packed := load(path) as PackedScene
	if not packed:
		return
	var inst := packed.instantiate() as Node3D
	inst.position = pos
	inst.scale = sc
	inst.rotation_degrees.y = rot_y_deg
	parent.add_child(inst)


func _spawn_enemies_and_boss(boss_spawn: Vector3) -> void:
	var enemy_scene := asset_config.dark_knight_enemy_scene if asset_config else null
	var boss_scene := asset_config.castle_boss_scene if asset_config else null

	for i: int in range(_enemy_spawn_points.size()):
		var e := EnemyAI.new()
		e.name = "WorldEnemy_%d" % (i + 1)
		e.custom_model_scene = enemy_scene
		e.position = _enemy_spawn_points[i]
		_generated_root.add_child(e)

	var boss := BossController.new()
	boss.name = "CitadelBoss"
	boss.custom_model_scene = boss_scene
	boss.minion_scene = enemy_scene
	boss.position = boss_spawn
	_generated_root.add_child(boss)
