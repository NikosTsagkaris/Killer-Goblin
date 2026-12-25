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
@export var map_size: float = 440.0
@export var tree_count: int = 900
@export var auto_generate_on_ready: bool = true
@export var spawn_ai_on_ready: bool = true
@export var use_baked_zones: bool = true
@export var baked_zones_dir: String = "res://world/zones"
@export var editor_regenerate: bool = false:
	set(value):
		if value and Engine.is_editor_hint():
			generate_world()
		editor_regenerate = false
@export var bake_zones_now: bool = false:
	set(value):
		if value and Engine.is_editor_hint():
			bake_all_zones_to_scenes()
		bake_zones_now = false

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

const GRID_SUBDIVS := 160
const VILLAGE_POS := Vector2(0.0, 150.0)
const CASTLE_POS := Vector2(0.0, -64.0)
const CAMP_E_POS := Vector2(96.0, 38.0)
const CAMP_SE_POS := Vector2(92.0, 128.0)
const CAMP_NE_POS := Vector2(105.0, -68.0)
const HAMLET_W_POS := Vector2(-88.0, 82.0)
const HAMLET_SW_POS := Vector2(-95.0, 145.0)
const FORT_W_POS := Vector2(-92.0, -24.0)
const FORT_E_POS := Vector2(72.0, -14.0)
const CRYPT_POS := Vector2(-46.0, -52.0)
const OUTPOST_S_POS := Vector2(-18.0, 92.0)
const WATCH_CROSS_POS := Vector2(28.0, 56.0)
const RUINS_SW_POS := Vector2(-120.0, 18.0)
const SHRINE_N_POS := Vector2(62.0, -128.0)
const TOWER_NW_POS := Vector2(-115.0, -110.0)

var _noise: FastNoiseLite
var _rng: RandomNumberGenerator
var _factory: ProceduralBuildingFactory
var _generated_root: Node3D
var _enemy_spawn_points: Array[Vector3] = []
var _zones: Array[WorldZone] = []
var _streamer: WorldStreamer
var _glb_cache: Dictionary = {}


func _ready() -> void:
	if Engine.is_editor_hint():
		if get_node_or_null("GeneratedWorld") == null:
			generate_world()
	elif auto_generate_on_ready:
		map_size = maxf(map_size, 440.0)
		tree_count = maxi(tree_count, 900)
		generate_world_progressive()


func generate_world() -> void:
	_clear_world()
	_init_tools()
	_enemy_spawn_points.clear()
	_zones.clear()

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
	_build_frontier_outposts()
	var boss_spawn := _build_grand_citadel()
	_build_wilderness()

	for z: WorldZone in _zones:
		z.finalize_zone()

	if not Engine.is_editor_hint():
		_streamer = WorldStreamer.new()
		_streamer.name = "WorldStreamer"
		_generated_root.add_child(_streamer)
		_streamer.register_zones(_zones)

	var nav := get_parent() as NavigationRegion3D
	if nav and not Engine.is_editor_hint():
		_configure_and_bake_nav(nav)

	if not Engine.is_editor_hint() and spawn_ai_on_ready:
		_spawn_enemies_and_boss(boss_spawn)

	emit_signal("world_generated", player_spawn, _enemy_spawn_points, boss_spawn)


func generate_world_progressive() -> void:
	_clear_world()
	_init_tools()
	_enemy_spawn_points.clear()
	_zones.clear()

	_generated_root = Node3D.new()
	_generated_root.name = "GeneratedWorld"
	add_child(_generated_root)

	# 1. Create critical spawn markers synchronously so game_controller._ready() finds them immediately
	var player_spawn := Vector3(0.0, get_height_at(0.0, 154.0) + 0.25, 154.0)
	var boss_spawn := Vector3(CASTLE_POS.x, 16.65, -105.5)
	_create_spawn_markers(player_spawn, boss_spawn)

	# 2. Build terrain, river & starting village immediately for the main menu & spawn
	_build_terrain()
	_build_river_and_bridges()
	_build_village()

	_streamer = WorldStreamer.new()
	_streamer.name = "WorldStreamer"
	_generated_root.add_child(_streamer)

	# 3. If pre-baked .tscn zone scenes exist, register them for async threaded streaming
	if use_baked_zones and _has_baked_zones():
		_attach_baked_zones()
		for z: WorldZone in _zones:
			z.finalize_zone()
		_streamer.register_zones(_zones)
		var nav_b := get_parent() as NavigationRegion3D
		if nav_b:
			_configure_and_bake_nav(nav_b)
		if spawn_ai_on_ready:
			_spawn_enemies_and_boss(boss_spawn)
		emit_signal("world_generated", player_spawn, _enemy_spawn_points, boss_spawn)
		return

	# 4. Otherwise build remaining zones progressively across frames (no startup freeze)
	_build_world_rest_async.call_deferred(player_spawn, boss_spawn)


func _build_world_rest_async(player_spawn: Vector3, boss_spawn: Vector3) -> void:
	var tree := get_tree()
	if not tree:
		return
	await tree.process_frame
	_build_grand_citadel()
	await tree.process_frame
	_build_raider_camps()
	await tree.process_frame
	_build_secondary_hamlets()
	await tree.process_frame
	_build_mini_castles()
	await tree.process_frame
	_build_underground_crypt()
	await tree.process_frame
	_build_frontier_outposts()
	await tree.process_frame
	_build_wilderness()

	for z: WorldZone in _zones:
		z.finalize_zone()
	if is_instance_valid(_streamer):
		_streamer.register_zones(_zones)

	var nav := get_parent() as NavigationRegion3D
	if nav:
		_configure_and_bake_nav(nav)

	if spawn_ai_on_ready:
		_spawn_enemies_and_boss(boss_spawn)

	emit_signal("world_generated", player_spawn, _enemy_spawn_points, boss_spawn)


func _create_spawn_markers(player_spawn: Vector3, boss_spawn: Vector3) -> void:
	var pm := Marker3D.new(); pm.name = "PlayerSpawnPoint"; pm.position = player_spawn
	_generated_root.add_child(pm)
	var bm := Marker3D.new(); bm.name = "BossSpawnPoint"; bm.position = boss_spawn
	_generated_root.add_child(bm)
	var spawns_cont := Node3D.new(); spawns_cont.name = "GoblinSpawnPoints"
	_generated_root.add_child(spawns_cont)
	var idx := 1
	for center: Vector2 in [CAMP_E_POS, CAMP_SE_POS, CAMP_NE_POS]:
		for s: int in range(3):
			var sa := float(s) * TAU / 3.0
			var sx := center.x + cos(sa) * 5.5
			var sz := center.y + sin(sa) * 5.5
			var sp := Vector3(sx, get_height_at(sx, sz) + 0.2, sz)
			var m := Marker3D.new(); m.name = "GoblinSpawn_%d" % idx; m.position = sp
			spawns_cont.add_child(m)
			idx += 1


func _has_baked_zones() -> bool:
	for zname: String in ["GrandCitadel", "SecondaryHamlets", "GoblinCamp_1", "GoblinCamp_4", "GoblinCamp_7", "MiniCastle_1", "MiniCastle_2", "UndergroundCrypt", "FrontierOutposts"]:
		if not ResourceLoader.exists(baked_zones_dir.path_join(zname + ".scn")):
			return false
	return true


func _attach_baked_zones() -> void:
	var specs := [
		["GrandCitadel", Vector2(CASTLE_POS.x, -76.0), 155.0, 95.0],
		["SecondaryHamlets", (HAMLET_W_POS + HAMLET_SW_POS) * 0.5, 115.0, 68.0],
		["GoblinCamp_1", CAMP_E_POS, 105.0, 60.0],
		["GoblinCamp_4", CAMP_SE_POS, 105.0, 60.0],
		["GoblinCamp_7", CAMP_NE_POS, 105.0, 60.0],
		["MiniCastle_1", FORT_W_POS, 110.0, 60.0],
		["MiniCastle_2", FORT_E_POS, 110.0, 60.0],
		["UndergroundCrypt", CRYPT_POS, 95.0, 55.0],
		["FrontierOutposts", Vector2(-15.0, 10.0), 220.0, 95.0],
	]
	for spec: Array in specs:
		var z := _create_zone(spec[0], spec[1], spec[2], spec[3])
		z.mark_deferred_scene(baked_zones_dir.path_join(spec[0] + ".scn"))
	_build_wilderness()


func ensure_zone_loaded(zone_name: String) -> void:
	for z: WorldZone in _zones:
		if is_instance_valid(z) and z.name == zone_name:
			z.ensure_loaded_sync()
			return


func bake_all_zones_to_scenes() -> void:
	generate_world()
	for z: WorldZone in _zones:
		var err := z.bake_to_scene(baked_zones_dir)
		if err != OK:
			push_warning("Failed to bake zone %s: %d" % [z.name, err])
	print("WorldGenerator: Baked %d zones to %s" % [_zones.size(), baked_zones_dir])


func _configure_and_bake_nav(nav: NavigationRegion3D) -> void:
	var nm := nav.navigation_mesh
	if nm:
		nm.cell_size = 0.5
		nm.cell_height = 0.35
		nm.agent_height = 2.1
		nm.agent_radius = 0.5
		nm.agent_max_climb = 0.7
		nm.sample_partition_type = NavigationMesh.SAMPLE_PARTITION_MONOTONE
		nm.filter_low_hanging_obstacles = true
		nm.filter_ledge_spans = true
		nm.filter_walkable_low_height_spans = true
	var map_rid := nav.get_navigation_map()
	NavigationServer3D.map_set_cell_size(map_rid, 0.5)
	NavigationServer3D.map_set_cell_height(map_rid, 0.35)
	NavigationServer3D.map_set_use_edge_connections(map_rid, false)
	nav.bake_navigation_mesh(true)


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
	h = lerpf(h, 0.0, _smooth_falloff(p.distance_to(VILLAGE_POS), 18.0, 28.0))
	h = lerpf(h, 1.0, _smooth_falloff(p.distance_to(CAMP_E_POS), 13.0, 20.0))
	h = lerpf(h, 0.5, _smooth_falloff(p.distance_to(CAMP_SE_POS), 12.0, 19.0))
	h = lerpf(h, 2.0, _smooth_falloff(p.distance_to(CAMP_NE_POS), 12.0, 19.0))
	h = lerpf(h, 1.0, _smooth_falloff(p.distance_to(HAMLET_W_POS), 13.0, 20.0))
	h = lerpf(h, 0.5, _smooth_falloff(p.distance_to(HAMLET_SW_POS), 12.0, 19.0))
	h = lerpf(h, 3.0, _smooth_falloff(p.distance_to(FORT_W_POS), 15.5, 22.5))
	h = lerpf(h, 3.0, _smooth_falloff(p.distance_to(FORT_E_POS), 15.0, 22.0))
	h = lerpf(h, 1.5, _smooth_falloff(p.distance_to(OUTPOST_S_POS), 10.0, 16.0))
	h = lerpf(h, 1.8, _smooth_falloff(p.distance_to(WATCH_CROSS_POS), 10.0, 16.0))
	h = lerpf(h, 1.0, _smooth_falloff(p.distance_to(RUINS_SW_POS), 12.0, 18.0))
	h = lerpf(h, 4.0, _smooth_falloff(p.distance_to(SHRINE_N_POS), 12.0, 18.0))
	h = lerpf(h, 4.5, _smooth_falloff(p.distance_to(TOWER_NW_POS), 12.0, 18.0))

	# Grand Citadel + Dungeon + East/West Wings Plateau (y = 10.0)
	var min_x_c := -41.0 if z <= -66.0 else -27.0
	var dx_c := maxf(min_x_c - x, maxf(x - 47.0, 0.0))
	var dz_c := maxf(-116.0 - z, maxf(z - (-38.0), 0.0))
	var d_plat := maxf(dx_c, dz_c)
	h = lerpf(h, 10.0, _smooth_falloff(d_plat, 2.0, 12.0))

	# Village -> Castle Ramp (0 -> 10)
	var d_castle_road := _dist_to_segment(p, VILLAGE_POS, Vector2(0.0, -38.0))
	if d_castle_road < 8.5 and z <= VILLAGE_POS.y and z >= -40.0:
		var t_cas := clampf((VILLAGE_POS.y - z) / (VILLAGE_POS.y - (-38.0)), 0.0, 1.0)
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
	# World Border invisible perimeter walls (+-208m)
	var border_lim := map_size * 0.47
	for b_cfg: Array in [
		[Vector3(map_size, 40.0, 4.0), Vector3(0.0, 15.0, -border_lim)],
		[Vector3(map_size, 40.0, 4.0), Vector3(0.0, 15.0, border_lim)],
		[Vector3(4.0, 40.0, map_size), Vector3(-border_lim, 15.0, 0.0)],
		[Vector3(4.0, 40.0, map_size), Vector3(border_lim, 15.0, 0.0)],
	]:
		_factory._add_box_col(_generated_root, b_cfg[0], b_cfg[1])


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

	# Wooden bridges crossing the river along main & flank roads
	_generated_root.add_child(_factory.create_bridge(Vector3(0.0, 0.35, 14.0), 0.0, 12.0, 5.8))
	_generated_root.add_child(_factory.create_bridge(Vector3(44.0, 0.85, 12.5), -0.3, 11.0, 4.8))
	_generated_root.add_child(_factory.create_bridge(Vector3(-58.0, 0.65, 13.5), 0.2, 11.5, 4.8))


func _create_zone(zname: String, center: Vector2, struct_r: float = 115.0, detail_r: float = 65.0) -> WorldZone:
	var z := WorldZone.new(zname, Vector3(center.x, 0.0, center.y), struct_r, detail_r)
	_generated_root.add_child(z)
	_zones.append(z)
	return z


func _build_village() -> Vector3:
	var zone := _create_zone("MainHubVillage", VILLAGE_POS, 120.0, 68.0)
	var v := zone.visual_root
	var vd := zone.detail_root
	v.add_child(_factory.create_well(Vector3(VILLAGE_POS.x, get_height_at(VILLAGE_POS.x, VILLAGE_POS.y), VILLAGE_POS.y)))

	var houses := [
		Vector2(-14, 140), Vector2(14, 140), Vector2(-17, 152),
		Vector2(17, 152), Vector2(-12, 163), Vector2(12, 163)
	]
	for hp: Vector2 in houses:
		var rot := atan2(VILLAGE_POS.x - hp.x, VILLAGE_POS.y - hp.y)
		v.add_child(_factory.create_village_house(Vector3(hp.x, get_height_at(hp.x, hp.y), hp.y), rot))

	vd.add_child(_factory.create_forge(Vector3(8.5, get_height_at(8.5, 146.0), 146.0), -0.6))
	vd.add_child(_factory.create_market_stall(Vector3(-8.0, get_height_at(-8.0, 148.0), 148.0), 0.5))
	vd.add_child(_factory.create_market_stall(Vector3(0.0, get_height_at(0.0, 162.0), 162.0), PI))
	_place_glb(vd, "res://assets/models/f16/glb/SM_F16_Cart_Two_Wheel_Hay_Loaded.glb", Vector3(-4.5, get_height_at(-4.5, 158.0), 158.0), Vector3.ONE, 35.0)
	_place_glb(vd, "res://assets/models/f16/glb/SM_F16_Barrel_Oak_Hooped.glb", Vector3(-6.0, get_height_at(-6.0, 146.0), 146.0), Vector3.ONE, 0.0)
	_place_glb(vd, "res://assets/models/f16/glb/SM_F16_Crate_Timber.glb", Vector3(-7.2, get_height_at(-7.2, 145.0), 145.0), Vector3.ONE, 25.0)
	_place_glb(vd, "res://assets/models/f16/glb/SM_F16_Table_Set_Watch_Supper.glb", Vector3(4.5, get_height_at(4.5, 156.0), 156.0), Vector3.ONE, 15.0)
	_place_glb(vd, "res://assets/models/f16/glb/SM_F16_Bush_Hazel.glb", Vector3(11.0, get_height_at(11.0, 144.0), 144.0), Vector3.ONE, 0.0)

	var sp := Vector3(0.0, get_height_at(0.0, 154.0) + 0.25, 154.0)
	if not _generated_root.has_node("PlayerSpawnPoint"):
		var pm := Marker3D.new(); pm.name = "PlayerSpawnPoint"; pm.position = sp
		_generated_root.add_child(pm)
	return sp


func _build_secondary_hamlets() -> void:
	var zone := _create_zone("SecondaryHamlets", (HAMLET_W_POS + HAMLET_SW_POS) * 0.5, 115.0, 68.0)
	var h := zone.visual_root
	var hd := zone.detail_root
	for center: Vector2 in [HAMLET_W_POS, HAMLET_SW_POS]:
		h.add_child(_factory.create_watchtower(Vector3(center.x, get_height_at(center.x, center.y), center.y), 2.6, 8.5))
		h.add_child(_factory.create_village_house(Vector3(center.x - 6.0, get_height_at(center.x - 6.0, center.y + 5.0), center.y + 5.0), 0.4))
		hd.add_child(_factory.create_loot_chest(Vector3(center.x + 4.5, get_height_at(center.x + 4.5, center.y + 2.0), center.y + 2.0)))
		_enemy_spawn_points.append(Vector3(center.x + 3.0, get_height_at(center.x + 3.0, center.y - 4.0) + 0.2, center.y - 4.0))
		_enemy_spawn_points.append(Vector3(center.x - 3.0, get_height_at(center.x - 3.0, center.y - 5.0) + 0.2, center.y - 5.0))


func _build_raider_camps() -> void:
	var spawns_cont := _generated_root.get_node_or_null("GoblinSpawnPoints") as Node3D
	var add_markers := (spawns_cont == null)
	if add_markers:
		spawns_cont = Node3D.new(); spawns_cont.name = "GoblinSpawnPoints"; _generated_root.add_child(spawns_cont)
	var idx := 1
	for center: Vector2 in [CAMP_E_POS, CAMP_SE_POS, CAMP_NE_POS]:
		var zone := _create_zone("GoblinCamp_%d" % idx, center, 105.0, 60.0)
		var c := zone.visual_root
		var cd := zone.detail_root
		cd.add_child(_factory.create_brazier(Vector3(center.x, get_height_at(center.x, center.y), center.y), true))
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
		cd.add_child(_factory.create_loot_chest(Vector3(center.x + 3.5, get_height_at(center.x + 3.5, center.y + 3.5), center.y + 3.5)))
		_place_glb(cd, "res://assets/models/f16/glb/SM_F16_Fire_Logs_Firedogs.glb", Vector3(center.x, get_height_at(center.x, center.y), center.y), Vector3.ONE * 1.4, 0.0)
		_place_glb(cd, "res://assets/models/f16/glb/SM_F16_Chopping_Block.glb", Vector3(center.x - 3.5, get_height_at(center.x - 3.5, center.y + 2.5), center.y + 2.5), Vector3.ONE, 25.0)
		_place_glb(cd, "res://assets/models/f16/glb/SM_F16_Sacks_Grain_Tied_Pair.glb", Vector3(center.x + 4.5, get_height_at(center.x + 4.5, center.y - 3.0), center.y - 3.0), Vector3.ONE, 15.0)
		_place_glb(cd, "res://assets/models/f16/glb/SM_F16_Cart_Two_Wheel.glb", Vector3(center.x - 5.0, get_height_at(center.x - 5.0, center.y - 4.0), center.y - 4.0), Vector3.ONE, -40.0)
		_place_glb(cd, "res://assets/models/dungeon/Skull.glb", Vector3(center.x - 4.0, get_height_at(center.x - 4.0, center.y), center.y), Vector3.ONE * 1.3, 0.0)
		for s: int in range(3):
			var sa := float(s) * TAU / 3.0
			var sp := Vector3(center.x + cos(sa) * 5.5, get_height_at(center.x + cos(sa) * 5.5, center.y + sin(sa) * 5.5) + 0.2, center.y + sin(sa) * 5.5)
			_enemy_spawn_points.append(sp)
			if add_markers:
				var m := Marker3D.new(); m.name = "GoblinSpawn_%d" % idx; m.position = sp; spawns_cont.add_child(m)
			idx += 1


func _build_mini_castles() -> void:
	var cob_muddy_xforms: Array[Transform3D] = []
	var f_idx := 0
	for center: Vector2 in [FORT_W_POS, FORT_E_POS]:
		f_idx += 1
		var zone := _create_zone("MiniCastle_%d" % f_idx, center, 110.0, 60.0)
		var mc := zone.visual_root
		var mcd := zone.detail_root
		var cy := get_height_at(center.x, center.y)
		for gx: int in range(-1, 2):
			for gz: int in range(-1, 2):
				cob_muddy_xforms.append(Transform3D(Basis.IDENTITY, Vector3(center.x + float(gx) * 4.0, cy + 0.06, center.y + float(gz) * 4.0)))
		mc.add_child(_factory.create_watchtower(Vector3(center.x - 6.0, cy, center.y - 6.0), 3.0, 10.0))
		mc.add_child(_factory.create_watchtower(Vector3(center.x + 6.0, cy, center.y + 6.0), 3.0, 10.0))
		mc.add_child(_factory.create_wall_segment(Vector3(center.x, cy, center.y - 6.0), Vector3(10.0, 6.5, 1.8), true))
		mc.add_child(_factory.create_wall_segment(Vector3(center.x - 6.0, cy, center.y), Vector3(1.8, 6.5, 10.0), false))
		mcd.add_child(_factory.create_brazier(Vector3(center.x - 3.5, cy, center.y - 3.5), false))
		mcd.add_child(_factory.create_loot_chest(Vector3(center.x, cy, center.y)))
		_place_glb(mcd, "res://assets/models/f16/glb/SM_F16_Barrel_Oak_Hooped.glb", Vector3(center.x + 3.2, cy, center.y - 4.0), Vector3.ONE, 0.0)
		_place_glb(mcd, "res://assets/models/f16/glb/SM_F16_Crate_Timber.glb", Vector3(center.x + 4.0, cy, center.y - 3.2), Vector3.ONE, 30.0)
		_enemy_spawn_points.append(Vector3(center.x + 2.5, cy + 0.2, center.y + 2.0))
		_enemy_spawn_points.append(Vector3(center.x - 2.5, cy + 0.2, center.y - 2.0))
	_batch_glb_multimesh(_generated_root, "MiniCastleCobblesMM", "res://assets/models/f16/glb/SM_F16_Ground_Cobbles_Muddy_4m.glb", cob_muddy_xforms, 85.0, true)


func _build_underground_crypt() -> void:
	var zone := _create_zone("UndergroundCrypt", CRYPT_POS, 95.0, 55.0)
	var cr := zone.visual_root
	var crd := zone.detail_root
	var cy := get_height_at(CRYPT_POS.x, CRYPT_POS.y)
	cr.add_child(_factory.create_obelisk(Vector3(CRYPT_POS.x - 3.5, cy, CRYPT_POS.y + 3.5)))
	cr.add_child(_factory.create_obelisk(Vector3(CRYPT_POS.x + 3.5, cy, CRYPT_POS.y + 3.5)))
	crd.add_child(_factory.create_brazier(Vector3(CRYPT_POS.x, cy, CRYPT_POS.y), true))
	crd.add_child(_factory.create_loot_chest(Vector3(CRYPT_POS.x, cy, CRYPT_POS.y - 4.0)))
	_place_glb(cr, "res://assets/models/dungeon/Column.glb", Vector3(CRYPT_POS.x - 5.5, cy, CRYPT_POS.y - 4.0), Vector3(1.0, 1.8, 1.0), 0.0)
	_factory._add_cyl_col(cr, 0.85, 7.0, Vector3(CRYPT_POS.x - 5.5, cy + 3.5, CRYPT_POS.y - 4.0))
	_place_glb(cr, "res://assets/models/dungeon/Column.glb", Vector3(CRYPT_POS.x + 5.5, cy, CRYPT_POS.y - 4.0), Vector3(1.0, 1.8, 1.0), 0.0)
	_factory._add_cyl_col(cr, 0.85, 7.0, Vector3(CRYPT_POS.x + 5.5, cy + 3.5, CRYPT_POS.y - 4.0))
	_place_glb(crd, "res://assets/models/dungeon/Skull.glb", Vector3(CRYPT_POS.x - 2.0, cy, CRYPT_POS.y - 3.5), Vector3.ONE * 1.4, 20.0)
	_enemy_spawn_points.append(Vector3(CRYPT_POS.x - 3.0, cy + 0.2, CRYPT_POS.y - 2.0))
	_enemy_spawn_points.append(Vector3(CRYPT_POS.x + 3.0, cy + 0.2, CRYPT_POS.y - 2.0))


func _build_frontier_outposts() -> void:
	var zone := _create_zone("FrontierOutposts", Vector2(-15.0, 10.0), 220.0, 95.0)
	var f := zone.visual_root
	var fd := zone.detail_root

	# 1. South Road Outpost & Crossroads Watchtower along the long road North
	for pos2: Vector2 in [OUTPOST_S_POS, WATCH_CROSS_POS]:
		var py := get_height_at(pos2.x, pos2.y)
		f.add_child(_factory.create_watchtower(Vector3(pos2.x, py, pos2.y), 2.8, 10.0))
		f.add_child(_factory.create_palisade_segment(Vector3(pos2.x + 4.5, py, pos2.y + 3.5), 0.4, 4.4))
		f.add_child(_factory.create_palisade_segment(Vector3(pos2.x - 4.5, py, pos2.y + 3.5), -0.4, 4.4))
		fd.add_child(_factory.create_brazier(Vector3(pos2.x, py, pos2.y + 4.2), true))
		fd.add_child(_factory.create_loot_chest(Vector3(pos2.x + 2.8, py, pos2.y - 2.2)))

	# 2. Sunken River Ruins & Far North Bloodstone Bastion & Shadow Shrine
	var ry := get_height_at(RUINS_SW_POS.x, RUINS_SW_POS.y)
	f.add_child(_factory.create_obelisk(Vector3(RUINS_SW_POS.x - 4.0, ry, RUINS_SW_POS.y)))
	f.add_child(_factory.create_obelisk(Vector3(RUINS_SW_POS.x + 4.0, ry, RUINS_SW_POS.y)))
	fd.add_child(_factory.create_brazier(Vector3(RUINS_SW_POS.x, ry, RUINS_SW_POS.y + 3.0), true))
	fd.add_child(_factory.create_loot_chest(Vector3(RUINS_SW_POS.x, ry, RUINS_SW_POS.y - 3.5)))

	var sy := get_height_at(SHRINE_N_POS.x, SHRINE_N_POS.y)
	f.add_child(_factory.create_obelisk(Vector3(SHRINE_N_POS.x - 4.5, sy, SHRINE_N_POS.y + 3.5)))
	f.add_child(_factory.create_obelisk(Vector3(SHRINE_N_POS.x + 4.5, sy, SHRINE_N_POS.y + 3.5)))
	f.add_child(_factory.create_obelisk(Vector3(SHRINE_N_POS.x, sy, SHRINE_N_POS.y - 4.5)))
	fd.add_child(_factory.create_brazier(Vector3(SHRINE_N_POS.x, sy, SHRINE_N_POS.y), true))
	fd.add_child(_factory.create_loot_chest(Vector3(SHRINE_N_POS.x, sy, SHRINE_N_POS.y - 2.0)))

	var ty := get_height_at(TOWER_NW_POS.x, TOWER_NW_POS.y)
	f.add_child(_factory.create_watchtower(Vector3(TOWER_NW_POS.x - 5.0, ty, TOWER_NW_POS.y - 5.0), 3.2, 12.0))
	f.add_child(_factory.create_wall_segment(Vector3(TOWER_NW_POS.x, ty, TOWER_NW_POS.y - 5.0), Vector3(10.0, 6.5, 1.8), true))
	fd.add_child(_factory.create_brazier(Vector3(TOWER_NW_POS.x, ty, TOWER_NW_POS.y + 2.0), true))
	fd.add_child(_factory.create_loot_chest(Vector3(TOWER_NW_POS.x + 3.0, ty, TOWER_NW_POS.y)))


func _build_grand_citadel() -> Vector3:
	var zone := _create_zone("GrandCitadel", Vector2(CASTLE_POS.x, -76.0), 155.0, 95.0)
	var cit := zone.visual_root
	var citd := zone.detail_root
	var cy := 10.0; var cx := CASTLE_POS.x

	var cob_std_xforms: Array[Transform3D] = []
	var cob_track_xforms: Array[Transform3D] = []
	var cob_mud_xforms: Array[Transform3D] = []

	# Warm stone floor slabs covering entire castle interior (eliminates green grass inside)
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.36, 0.34, 0.30)
	floor_mat.roughness = 0.92
	var maze_mat := StandardMaterial3D.new()
	maze_mat.albedo_color = Color(0.52, 0.46, 0.38)
	maze_mat.roughness = 0.88
	_factory._add_solid_box(cit, Vector3(44.0, 0.5, 70.0), Vector3(cx, cy - 0.19, -77.0), floor_mat)
	_factory._add_solid_box(cit, Vector3(22.0, 0.5, 56.0), Vector3(cx + 33.0, cy - 0.19, -70.0), floor_mat)
	_factory._add_solid_box(cit, Vector3(16.0, 0.5, 44.0), Vector3(cx - 30.0, cy - 0.19, -90.0), floor_mat)

	# 1. Outer Courtyard Cobblestones (flat cobbles without raised bollards)
	for gx: int in range(-5, 6):
		for gz: int in range(-4, 6):
			var xf := Transform3D(Basis.IDENTITY, Vector3(cx + float(gx) * 4.0, cy + 0.08, -60.0 + float(gz) * 4.0))
			if (abs(gx) + abs(gz)) % 3 == 0:
				cob_mud_xforms.append(xf)
			else:
				cob_std_xforms.append(xf)

	# 2. Outer Curtain Walls (watertight, walkable upper ramparts), Corner Towers & Gatehouse (z = -42)
	for sx: int in [-1, 1]:
		cit.add_child(_factory.create_watchtower(Vector3(cx + float(sx) * 22.0, cy, -42.0), 4.2, 14.5))
	cit.add_child(_factory.create_watchtower(Vector3(cx - 22.0, cy, -68.0), 4.2, 14.5))
	cit.add_child(_factory.create_wall_segment(Vector3(cx - 22.0, cy, -55.0), Vector3(2.2, 8.2, 26.0), false, true, -1))
	# East inner wall (x = +22) split with 4m archways at z = -60 and z = -88 into East Grand Wing
	cit.add_child(_factory.create_wall_segment(Vector3(cx + 22.0, cy, -50.0), Vector3(2.2, 8.2, 16.0), false, true, 1))
	cit.add_child(_factory.create_wall_segment(Vector3(cx + 22.0, cy, -74.0), Vector3(2.2, 8.2, 24.0), false, true, 1))
	cit.add_child(_factory.create_wall_segment(Vector3(cx + 22.0, cy, -94.0), Vector3(2.2, 8.2, 8.0), false, true, 1))
	cit.add_child(_factory.create_wall_segment(Vector3(cx - 15.0, cy, -42.0), Vector3(15.0, 8.2, 2.2), true, true, 1))
	cit.add_child(_factory.create_wall_segment(Vector3(cx + 15.0, cy, -42.0), Vector3(15.0, 8.2, 2.2), true, true, 1))
	cit.add_child(_factory.create_f16_gatehouse(Vector3(cx, cy, -42.0), "Castle Gate"))

	# Stone Stairs to Upper Floor Ramparts (y = cy + 6.4) + Corner Bypass Bridges + Upper Rampart Chests & Traps
	cit.add_child(_factory.create_stone_stair(Vector3(cx - 20.6, cy, -47.5), 0.0, 1.0))
	cit.add_child(_factory.create_stone_stair(Vector3(cx + 19.0, cy, -47.5), 0.0, 1.0))
	_add_dungeon_roof(cit, Vector3(cx - 17.8, cy + 6.15, -73.8), Vector3(5.6, 0.5, 5.6))
	_add_dungeon_roof(cit, Vector3(cx + 17.8, cy + 6.15, -73.8), Vector3(5.6, 0.5, 5.6))
	citd.add_child(_factory.create_loot_chest(Vector3(cx - 21.6, cy + 6.4, -64.0)))
	citd.add_child(_factory.create_loot_chest(Vector3(cx + 21.6, cy + 6.4, -64.0)))
	_add_spike_trap(citd, Vector3(cx - 21.6, cy + 6.4, -60.0), 0.0)
	_add_spike_trap(citd, Vector3(cx + 21.6, cy + 6.4, -60.0), 1.4)
	_add_spike_trap(citd, Vector3(cx - 12.0, cy + 6.4, -78.0), 0.7)

	# Courtyard Spike Trap Gauntlet
	_add_spike_trap(citd, Vector3(cx - 2.2, cy + 0.09, -50.0), 0.0)
	_add_spike_trap(citd, Vector3(cx + 2.2, cy + 0.09, -50.0), 1.5)
	_add_spike_trap(citd, Vector3(cx, cy + 0.09, -61.0), 0.8)
	_add_spike_trap(citd, Vector3(cx, cy + 0.09, -69.0), 2.1)

	# Courtyard details, guard chamber, skybridge & garrison props
	# Courtyard Skybridge connecting West & East upper ramparts (y = cy + 6.4, z = -58)
	_add_dungeon_roof(cit, Vector3(cx, cy + 6.15, -58.0), Vector3(42.0, 0.5, 4.2))
	# Leave x=-21..-17 and x=+17..+21 open on South parapet (z=-56) so Courtyard stairs land cleanly
	_factory._add_solid_box(cit, Vector3(34.0, 1.1, 0.35), Vector3(cx, cy + 6.95, -56.0), _factory._dark_stone_mat)
	_factory._add_solid_box(cit, Vector3(42.0, 1.1, 0.35), Vector3(cx, cy + 6.95, -60.0), _factory._dark_stone_mat)
	_place_glb(cit, "res://assets/models/dungeon/Column.glb", Vector3(cx - 7.5, cy, -58.0), Vector3(1.1, 1.65, 1.1), 0.0)
	_factory._add_cyl_col(cit, 0.9, 6.4, Vector3(cx - 7.5, cy + 3.2, -58.0))
	_place_glb(cit, "res://assets/models/dungeon/Column.glb", Vector3(cx + 7.5, cy, -58.0), Vector3(1.1, 1.65, 1.1), 0.0)
	_factory._add_cyl_col(cit, 0.9, 6.4, Vector3(cx + 7.5, cy + 3.2, -58.0))
	citd.add_child(_factory.create_brazier(Vector3(cx, cy + 6.4, -58.0), true))
	citd.add_child(_factory.create_loot_chest(Vector3(cx + 3.5, cy + 6.4, -58.0)))

	# Watertight perimeter backing colliders around expanded East (+44) & West (-38) wings
	_factory._add_box_col(cit, Vector3(1.0, 10.0, 28.0), Vector3(cx - 23.2, cy + 5.0, -55.0))
	_factory._add_box_col(cit, Vector3(1.0, 12.0, 46.0), Vector3(cx - 39.2, cy + 6.0, -90.0))
	_factory._add_box_col(cit, Vector3(18.0, 12.0, 1.0), Vector3(cx - 30.0, cy + 6.0, -68.0))
	_factory._add_box_col(cit, Vector3(28.0, 12.0, 1.0), Vector3(cx - 25.0, cy + 6.0, -113.2))
	_factory._add_box_col(cit, Vector3(1.0, 12.0, 58.0), Vector3(cx + 45.2, cy + 6.0, -70.0))
	_factory._add_box_col(cit, Vector3(24.0, 12.0, 1.0), Vector3(cx + 33.0, cy + 6.0, -41.0))
	_factory._add_box_col(cit, Vector3(24.0, 12.0, 1.0), Vector3(cx + 33.0, cy + 6.0, -99.0))
	_factory._add_box_col(cit, Vector3(1.0, 14.0, 16.0), Vector3(cx + 13.2, cy + 7.0, -105.0))
	_factory._add_box_col(cit, Vector3(26.0, 14.0, 1.0), Vector3(cx, cy + 7.0, -113.2))

	# 2D. BRAND NEW EAST GRAND WING (x = +22..+44, z = -42..-98, 22m x 56m expansion!)
	cit.add_child(_factory.create_watchtower(Vector3(cx + 44.0, cy, -42.0), 4.2, 15.0))
	cit.add_child(_factory.create_watchtower(Vector3(cx + 44.0, cy, -98.0), 4.2, 15.0))
	cit.add_child(_factory.create_wall_segment(Vector3(cx + 44.0, cy, -70.0), Vector3(2.2, 8.2, 56.0), false, true, 1))
	cit.add_child(_factory.create_wall_segment(Vector3(cx + 33.0, cy, -42.0), Vector3(22.0, 8.2, 2.2), true, true, 1))
	cit.add_child(_factory.create_wall_segment(Vector3(cx + 33.0, cy, -98.0), Vector3(22.0, 8.2, 2.2), true, true, 1))
	# Cobblestone floor for the entire East Grand Wing
	for ex: int in range(6, 11):
		for ez: int in range(-9, 5):
			var exf := Transform3D(Basis.IDENTITY, Vector3(cx + float(ex) * 4.0, cy + 0.08, -60.0 + float(ez) * 4.0))
			cob_std_xforms.append(exf)
	# Roofed 2nd-floor terrace over North half of East Grand Wing (z = -70..-98, leaving stairwell cutout x=40.5..44, z=-69..-78.5)
	_add_dungeon_roof(cit, Vector3(cx + 31.25, cy + 6.15, -84.0), Vector3(18.5, 0.5, 28.0))
	_add_dungeon_roof(cit, Vector3(cx + 42.25, cy + 6.15, -88.25), Vector3(3.5, 0.5, 19.5))
	cit.add_child(_factory.create_stone_stair(Vector3(cx + 41.2, cy, -69.5), 0.0, 1.0))
	# East Wing Multi-Room Labyrinth (Banquet Hall, Prison Cells, Winding Maze & Vault)
	_factory._add_solid_box(cit, Vector3(16.0, 4.5, 1.0), Vector3(cx + 30.0, cy + 2.25, -52.0), maze_mat)
	_factory._add_solid_box(cit, Vector3(10.0, 4.5, 1.0), Vector3(cx + 32.5, cy + 2.25, -64.0), maze_mat)
	_factory._add_solid_box(cit, Vector3(1.0, 4.5, 8.0), Vector3(cx + 32.0, cy + 2.25, -58.0), maze_mat)
	_factory._add_solid_box(cit, Vector3(12.0, 6.0, 1.0), Vector3(cx + 28.0, cy + 3.0, -76.0), maze_mat)
	_factory._add_solid_box(cit, Vector3(12.0, 6.0, 1.0), Vector3(cx + 37.0, cy + 3.0, -84.0), maze_mat)
	_factory._add_solid_box(cit, Vector3(1.0, 6.0, 10.0), Vector3(cx + 31.0, cy + 3.0, -92.0), maze_mat)
	_place_glb(citd, "res://assets/models/dungeon/Table_Big.glb", Vector3(cx + 27.5, cy, -47.0), Vector3.ONE, 0.0)
	_factory._add_box_col(cit, Vector3(2.8, 1.4, 1.6), Vector3(cx + 27.5, cy + 0.7, -47.0))
	_place_glb(citd, "res://assets/models/f16/glb/SM_F16_Fireplace_Hooded_Stone.glb", Vector3(cx + 33.0, cy, -43.6), Vector3.ONE * 1.2, 0.0)
	_factory._add_box_col(cit, Vector3(2.6, 3.6, 1.4), Vector3(cx + 33.0, cy + 1.8, -44.2))
	_place_glb(citd, "res://assets/models/dungeon/Column.glb", Vector3(cx + 27.5, cy, -80.0), Vector3(1.1, 1.85, 1.1), 0.0)
	_factory._add_cyl_col(cit, 0.9, 6.4, Vector3(cx + 27.5, cy + 3.2, -80.0))
	_place_glb(citd, "res://assets/models/dungeon/Column.glb", Vector3(cx + 37.5, cy, -91.0), Vector3(1.1, 1.85, 1.1), 0.0)
	_factory._add_cyl_col(cit, 0.9, 6.4, Vector3(cx + 37.5, cy + 3.2, -91.0))
	_add_spike_trap(citd, Vector3(cx + 36.5, cy + 0.08, -58.0), 0.3)
	_add_spike_trap(citd, Vector3(cx + 34.0, cy + 0.08, -80.0), 1.4)
	citd.add_child(_factory.create_brazier(Vector3(cx + 40.0, cy, -46.5), true))
	citd.add_child(_factory.create_brazier(Vector3(cx + 35.0, cy, -94.0), true))
	citd.add_child(_factory.create_loot_chest(Vector3(cx + 41.0, cy, -46.0)))
	citd.add_child(_factory.create_loot_chest(Vector3(cx + 36.0, cy, -94.5)))
	var sanctum_key := (load("res://world/SanctumKeyInteractable.gd") as GDScript).new() as Node3D
	sanctum_key.position = Vector3(cx + 34.5, cy, -91.5)
	citd.add_child(sanctum_key)
	citd.add_child(_factory.create_loot_chest(Vector3(cx + 34.0, cy + 6.4, -90.0)))

	# 2E. BRAND NEW WEST CATACOMBS & SIEGE WING (x = -38..-22, z = -68..-112, 16m x 44m expansion!)
	cit.add_child(_factory.create_watchtower(Vector3(cx - 38.0, cy, -68.0), 4.2, 15.0))
	cit.add_child(_factory.create_watchtower(Vector3(cx - 38.0, cy, -112.0), 4.2, 15.0))
	cit.add_child(_factory.create_wall_segment(Vector3(cx - 38.0, cy, -90.0), Vector3(2.2, 8.2, 44.0), false, true, -1))
	cit.add_child(_factory.create_wall_segment(Vector3(cx - 30.0, cy, -68.0), Vector3(16.0, 8.2, 2.2), true, true, 1))
	cit.add_child(_factory.create_wall_segment(Vector3(cx - 25.0, cy, -112.0), Vector3(26.0, 12.0, 2.2), true))
	for wx2: int in range(-9, -5):
		for wz2: int in range(-12, -1):
			cob_mud_xforms.append(Transform3D(Basis.IDENTITY, Vector3(cx + float(wx2) * 4.0, cy + 0.08, -60.0 + float(wz2) * 4.0)))
	# West Catacombs roof leaving stairwell cutout over x=-37..-34, z=-98..-107.5
	_add_dungeon_roof(cit, Vector3(cx - 30.0, cy + 6.15, -83.0), Vector3(16.0, 0.5, 30.0))
	_add_dungeon_roof(cit, Vector3(cx - 28.0, cy + 6.15, -105.0), Vector3(12.0, 0.5, 14.0))
	_add_dungeon_roof(cit, Vector3(cx - 36.0, cy + 6.15, -109.75), Vector3(4.0, 0.5, 4.5))
	# Catacombs Labyrinth Baffles + Siege Gallery Stair to 2nd Floor
	_factory._add_solid_box(cit, Vector3(10.0, 6.0, 1.0), Vector3(cx - 33.0, cy + 3.0, -76.0), maze_mat)
	_factory._add_solid_box(cit, Vector3(10.0, 6.0, 1.0), Vector3(cx - 27.0, cy + 3.0, -84.0), maze_mat)
	_factory._add_solid_box(cit, Vector3(10.0, 6.0, 1.0), Vector3(cx - 33.0, cy + 3.0, -93.0), maze_mat)
	_factory._add_solid_box(cit, Vector3(1.0, 6.0, 8.0), Vector3(cx - 28.0, cy + 3.0, -102.0), maze_mat)
	cit.add_child(_factory.create_stone_stair(Vector3(cx - 36.2, cy, -98.5), 0.0, 1.0))
	_add_spike_trap(citd, Vector3(cx - 30.0, cy + 0.05, -80.0), 0.9)
	_add_spike_trap(citd, Vector3(cx - 30.0, cy + 0.05, -98.0), 2.0)
	_place_glb(citd, "res://assets/models/dungeon/Skull.glb", Vector3(cx - 35.5, cy, -71.5), Vector3.ONE * 1.5, 25.0)
	citd.add_child(_factory.create_brazier(Vector3(cx - 35.0, cy, -72.0), true))
	citd.add_child(_factory.create_brazier(Vector3(cx - 34.0, cy, -102.0), true))
	citd.add_child(_factory.create_loot_chest(Vector3(cx - 35.5, cy, -73.0)))
	citd.add_child(_factory.create_loot_chest(Vector3(cx - 34.5, cy, -109.0)))

	# Courtyard Armory, Well & Rooms
	citd.add_child(_factory.create_well(Vector3(cx - 4.8, cy, -54.0)))
	_place_glb(citd, "res://assets/models/f16/glb/SM_F16_Table_Trestle_Oak.glb", Vector3(cx - 15.0, cy, -56.0), Vector3.ONE, 15.0)
	_factory._add_box_col(cit, Vector3(2.0, 1.2, 0.9), Vector3(cx - 15.0, cy + 0.6, -56.0))
	_place_glb(citd, "res://assets/models/f16/glb/SM_F16_Bench_Oak.glb", Vector3(cx - 15.0, cy, -57.5), Vector3.ONE, 15.0)
	_factory._add_box_col(cit, Vector3(1.5, 0.8, 0.5), Vector3(cx - 15.0, cy + 0.4, -57.5))
	_place_glb(citd, "res://assets/models/f16/glb/SM_F16_Rack_Spears_Wall.glb", Vector3(cx - 20.6, cy, -62.0), Vector3.ONE, 90.0)
	_place_glb(citd, "res://assets/models/f16/glb/SM_F16_Barrel_Rainwater_Open.glb", Vector3(cx - 18.5, cy, -66.5), Vector3.ONE, 0.0)
	_factory._add_cyl_col(cit, 0.4, 1.0, Vector3(cx - 18.5, cy + 0.5, -66.5))

	# 2B. West Courtyard Barracks & Armory Room (x = -18..-8, z = -50..-68, leaving x=-21..-18 clear for stair)
	_factory._add_solid_box(cit, Vector3(10.0, 4.2, 1.0), Vector3(cx - 13.0, cy + 2.1, -50.0), maze_mat)
	_factory._add_solid_box(cit, Vector3(4.5, 4.2, 1.0), Vector3(cx - 10.25, cy + 2.1, -68.0), maze_mat)
	_factory._add_solid_box(cit, Vector3(4.5, 4.2, 1.0), Vector3(cx - 18.75, cy + 2.1, -68.0), maze_mat)
	_factory._add_solid_box(cit, Vector3(1.0, 4.2, 3.0), Vector3(cx - 8.0, cy + 2.1, -51.5), maze_mat)
	_factory._add_solid_box(cit, Vector3(1.0, 4.2, 12.0), Vector3(cx - 8.0, cy + 2.1, -62.0), maze_mat)
	# Internal divider inside Barracks creating Armory Alcove
	_factory._add_solid_box(cit, Vector3(6.5, 4.2, 1.0), Vector3(cx - 17.75, cy + 2.1, -59.0), maze_mat)
	citd.add_child(_factory.create_brazier(Vector3(cx - 12.5, cy, -54.5), true))
	citd.add_child(_factory.create_loot_chest(Vector3(cx - 18.5, cy, -64.0)))

	# 2C. East Courtyard Stone Labyrinth (x = +8..+18 at z=-50 so Courtyard_E stair is clear)
	_factory._add_solid_box(cit, Vector3(10.0, 3.8, 1.0), Vector3(cx + 13.0, cy + 1.9, -50.0), maze_mat)
	_factory._add_solid_box(cit, Vector3(1.0, 3.8, 2.5), Vector3(cx + 8.0, cy + 1.9, -51.25), maze_mat)
	_factory._add_solid_box(cit, Vector3(1.0, 3.8, 14.5), Vector3(cx + 8.0, cy + 1.9, -62.75), maze_mat)
	_factory._add_solid_box(cit, Vector3(4.5, 3.8, 1.0), Vector3(cx + 10.25, cy + 1.9, -70.0), maze_mat)
	_factory._add_solid_box(cit, Vector3(4.5, 3.8, 1.0), Vector3(cx + 18.75, cy + 1.9, -70.0), maze_mat)
	# Maze interior baffles
	_factory._add_solid_box(cit, Vector3(8.0, 3.8, 1.0), Vector3(cx + 12.0, cy + 1.9, -55.0), maze_mat)
	_factory._add_solid_box(cit, Vector3(8.0, 3.8, 1.0), Vector3(cx + 16.5, cy + 1.9, -60.0), maze_mat)
	_factory._add_solid_box(cit, Vector3(8.0, 3.8, 1.0), Vector3(cx + 12.0, cy + 1.9, -65.0), maze_mat)
	_factory._add_solid_box(cit, Vector3(1.0, 3.8, 5.0), Vector3(cx + 16.0, cy + 1.9, -52.5), maze_mat)
	_add_spike_trap(citd, Vector3(cx + 13.0, cy + 0.05, -57.5), 0.5)
	_add_spike_trap(citd, Vector3(cx + 13.0, cy + 0.05, -62.5), 1.9)
	citd.add_child(_factory.create_brazier(Vector3(cx + 18.8, cy, -52.5), true))
	citd.add_child(_factory.create_loot_chest(Vector3(cx + 18.8, cy, -57.5)))

	_place_glb(citd, "res://assets/models/f16/glb/SM_F16_Flag_Pennon_Green_White.glb", Vector3(cx - 5.0, cy + 8.2, -41.5), Vector3.ONE, 0.0)
	_place_glb(citd, "res://assets/models/f16/glb/SM_F16_Flag_Pennon_Green_White.glb", Vector3(cx + 5.0, cy + 8.2, -41.5), Vector3.ONE, 0.0)
	_place_glb(citd, "res://assets/models/f16/glb/SM_F16_Cart_Two_Wheel.glb", Vector3(cx + 4.5, cy, -62.0), Vector3.ONE, -35.0)
	_factory._add_box_col(cit, Vector3(2.0, 1.5, 2.8), Vector3(cx + 4.5, cy + 0.75, -62.0))
	_place_glb(citd, "res://assets/models/f16/glb/SM_F16_Barrel_Oak_Hooped.glb", Vector3(cx - 13.5, cy, -64.0), Vector3.ONE, 0.0)
	_factory._add_cyl_col(cit, 0.4, 1.0, Vector3(cx - 13.5, cy + 0.5, -64.0))
	_place_glb(citd, "res://assets/models/f16/glb/SM_F16_Crate_Timber.glb", Vector3(cx - 14.5, cy, -62.5), Vector3.ONE, 20.0)
	_factory._add_box_col(cit, Vector3(0.85, 0.6, 0.65), Vector3(cx - 14.5, cy + 0.3, -62.5))
	_place_glb(citd, "res://assets/models/f16/glb/SM_F16_Hay_Pile_Loose.glb", Vector3(cx + 5.0, cy, -65.0), Vector3.ONE, 40.0)
	citd.add_child(_factory.create_brazier(Vector3(cx - 6.0, cy, -52.0), true))
	citd.add_child(_factory.create_brazier(Vector3(cx + 6.0, cy, -52.0), true))
	citd.add_child(_factory.create_loot_chest(Vector3(cx - 16.0, cy, -72.0)))
	citd.add_child(_factory.create_loot_chest(Vector3(cx + 16.0, cy, -72.0)))

	# 3. Inner Dungeon Gatehouse (z = -78) & 3-Wing Stone Dungeon Labyrinth (z = -78 to -98)
	# South wall segments at z = -78 with side doorways at x = -15 and x = +15 into flanking wings
	cit.add_child(_factory.create_wall_segment(Vector3(cx - 19.5, cy, -78.0), Vector3(5.0, 8.2, 2.2), true, true, 0))
	cit.add_child(_factory.create_wall_segment(Vector3(cx - 10.2, cy, -78.0), Vector3(5.5, 8.2, 2.2), true, true, 0))
	cit.add_child(_factory.create_wall_segment(Vector3(cx + 10.2, cy, -78.0), Vector3(5.5, 8.2, 2.2), true, true, 0))
	cit.add_child(_factory.create_wall_segment(Vector3(cx + 19.5, cy, -78.0), Vector3(5.0, 8.2, 2.2), true, true, 0))
	cit.add_child(_factory.create_f16_gatehouse(Vector3(cx, cy, -78.0), "Dungeon Gate"))
	# Upper rampart bypass around Inner Gatehouse (z = -78) onto 2nd-floor Dungeon Skybridge
	_add_dungeon_roof(cit, Vector3(cx - 10.0, cy + 6.15, -80.5), Vector3(5.0, 0.5, 5.0))
	_add_dungeon_roof(cit, Vector3(cx + 10.0, cy + 6.15, -80.5), Vector3(5.0, 0.5, 5.0))

	# Split central Dungeon Hall side walls (x = +-8.5) to open 4m archways at z = -88 into West & East Wings
	cit.add_child(_factory.create_wall_segment(Vector3(cx - 8.5, cy, -82.0), Vector3(2.2, 8.2, 8.0), false))
	cit.add_child(_factory.create_wall_segment(Vector3(cx - 8.5, cy, -94.0), Vector3(2.2, 8.2, 8.0), false))
	cit.add_child(_factory.create_wall_segment(Vector3(cx + 8.5, cy, -82.0), Vector3(2.2, 8.2, 8.0), false))
	cit.add_child(_factory.create_wall_segment(Vector3(cx + 8.5, cy, -94.0), Vector3(2.2, 8.2, 8.0), false))
	# West Wing divider walls (x = -22) split for 4m archway at z = -88; North Wing Walls (z = -98)
	cit.add_child(_factory.create_wall_segment(Vector3(cx - 22.0, cy, -82.0), Vector3(2.2, 8.2, 8.0), false))
	cit.add_child(_factory.create_wall_segment(Vector3(cx - 22.0, cy, -94.0), Vector3(2.2, 8.2, 8.0), false))
	cit.add_child(_factory.create_wall_segment(Vector3(cx - 15.2, cy, -98.0), Vector3(13.5, 8.2, 2.2), true, true, 1))
	cit.add_child(_factory.create_wall_segment(Vector3(cx + 15.2, cy, -98.0), Vector3(13.5, 8.2, 2.2), true, true, 1))
	# 2nd-Floor Upper Walkway / Roof over Central Dungeon Hall + Flanking Wings (y = cy + 6.4)
	_add_dungeon_roof(cit, Vector3(cx, cy + 6.15, -88.0), Vector3(44.5, 0.5, 20.5))

	# 3B. West Crypt Labyrinth Wing (x = -21..-9, z = -78..-98)
	_factory._add_solid_box(cit, Vector3(8.5, 6.0, 1.0), Vector3(cx - 16.5, cy + 3.0, -83.5), maze_mat)
	_factory._add_solid_box(cit, Vector3(8.5, 6.0, 1.0), Vector3(cx - 13.0, cy + 3.0, -90.5), maze_mat)
	_factory._add_solid_box(cit, Vector3(1.0, 6.0, 6.5), Vector3(cx - 16.5, cy + 3.0, -94.0), maze_mat)
	_add_spike_trap(citd, Vector3(cx - 14.5, cy + 0.05, -87.0), 0.4)
	citd.add_child(_factory.create_brazier(Vector3(cx - 19.2, cy, -80.5), true))
	citd.add_child(_factory.create_brazier(Vector3(cx - 19.2, cy, -95.2), true))
	_place_glb(citd, "res://assets/models/dungeon/Skull.glb", Vector3(cx - 18.0, cy, -92.0), Vector3.ONE * 1.4, 30.0)
	citd.add_child(_factory.create_loot_chest(Vector3(cx - 19.5, cy, -95.5)))

	# 3C. East Vault & Torture Labyrinth Wing (x = +9..+21, z = -78..-98)
	_factory._add_solid_box(cit, Vector3(8.5, 6.0, 1.0), Vector3(cx + 16.5, cy + 3.0, -83.5), maze_mat)
	_factory._add_solid_box(cit, Vector3(8.5, 6.0, 1.0), Vector3(cx + 13.0, cy + 3.0, -90.5), maze_mat)
	_factory._add_solid_box(cit, Vector3(1.0, 6.0, 6.5), Vector3(cx + 16.5, cy + 3.0, -94.0), maze_mat)
	_add_spike_trap(citd, Vector3(cx + 14.5, cy + 0.05, -87.0), 1.6)
	citd.add_child(_factory.create_brazier(Vector3(cx + 19.2, cy, -80.5), true))
	citd.add_child(_factory.create_brazier(Vector3(cx + 19.2, cy, -95.2), true))
	_place_glb(citd, "res://assets/models/dungeon/Banner_wall.glb", Vector3(cx + 20.5, cy + 3.0, -82.0), Vector3.ONE * 1.3, -90.0)
	_place_glb(citd, "res://assets/models/dungeon/Sword_WallMount.glb", Vector3(cx + 20.5, cy + 2.4, -93.5), Vector3.ONE * 1.3, -90.0)
	citd.add_child(_factory.create_loot_chest(Vector3(cx + 19.5, cy, -95.5)))
	# Cobblestones inside West & East Dungeon Wings
	for wz: float in [-81.0, -85.0, -89.0, -93.0, -97.0]:
		for wx: float in [-19.0, -15.0, -11.0, 11.0, 15.0, 19.0]:
			cob_mud_xforms.append(Transform3D(Basis.IDENTITY, Vector3(cx + wx, cy + 0.08, wz)))
	# Parapets along outer 2nd-floor West & East Wing Terraces
	_factory._add_solid_box(cit, Vector3(0.5, 1.4, 28.0), Vector3(cx - 37.2, cy + 7.1, -90.0), _factory._dark_stone_mat)
	_factory._add_solid_box(cit, Vector3(0.5, 1.4, 28.0), Vector3(cx + 43.2, cy + 7.1, -84.0), _factory._dark_stone_mat)
	for dz: float in [-81.0, -85.0, -89.0, -93.0, -97.0]:
		for dx: float in [-4.0, 0.0, 4.0]:
			cob_mud_xforms.append(Transform3D(Basis.IDENTITY, Vector3(cx + dx, cy + 0.08, dz)))
	for pz: float in [-84.0, -92.0]:
		_place_glb(cit, "res://assets/models/dungeon/Column.glb", Vector3(cx - 5.2, cy, pz), Vector3(1.1, 1.85, 1.1), 0.0)
		_factory._add_cyl_col(cit, 0.9, 7.5, Vector3(cx - 5.2, cy + 3.75, pz))
		_place_glb(cit, "res://assets/models/dungeon/Column.glb", Vector3(cx + 5.2, cy, pz), Vector3(1.1, 1.85, 1.1), 0.0)
		_factory._add_cyl_col(cit, 0.9, 7.5, Vector3(cx + 5.2, cy + 3.75, pz))
		citd.add_child(_factory.create_brazier(Vector3(cx - 4.2, cy, pz + 1.4), true))
		citd.add_child(_factory.create_brazier(Vector3(cx + 4.2, cy, pz + 1.4), true))
		_place_glb(citd, "res://assets/models/dungeon/Skull.glb", Vector3(cx - 6.8, cy, pz - 1.2), Vector3.ONE * 1.2, 25.0)
		_place_glb(citd, "res://assets/models/dungeon/Banner_wall.glb", Vector3(cx - 7.3, cy + 3.0, pz), Vector3.ONE * 1.3, 90.0)
		_place_glb(citd, "res://assets/models/dungeon/Banner_wall.glb", Vector3(cx + 7.3, cy + 3.0, pz), Vector3.ONE * 1.3, -90.0)
		_place_glb(citd, "res://assets/models/dungeon/Sword_WallMount.glb", Vector3(cx - 7.3, cy + 2.4, pz - 2.0), Vector3.ONE * 1.3, 90.0)
		_place_glb(citd, "res://assets/models/dungeon/Sword_WallMount.glb", Vector3(cx + 7.3, cy + 2.4, pz - 2.0), Vector3.ONE * 1.3, -90.0)
	_place_glb(citd, "res://assets/models/dungeon/Table_Big.glb", Vector3(cx - 6.2, cy, -83.5), Vector3.ONE, 90.0)
	_factory._add_box_col(cit, Vector3(1.6, 1.4, 2.8), Vector3(cx - 6.2, cy + 0.7, -83.5))
	citd.add_child(_factory.create_loot_chest(Vector3(cx + 6.5, cy, -83.5)))

	# Dungeon Hall Spike Trap Gauntlet
	_add_spike_trap(citd, Vector3(cx - 2.0, cy + 0.05, -82.0), 0.0)
	_add_spike_trap(citd, Vector3(cx + 2.0, cy + 0.05, -86.0), 1.3)
	_add_spike_trap(citd, Vector3(cx - 2.0, cy + 0.05, -90.0), 2.2)
	_add_spike_trap(citd, Vector3(cx + 2.0, cy + 0.05, -94.0), 0.6)
	_add_spike_trap(citd, Vector3(cx, cy + 0.05, -96.8), 1.8)

	# 4. Two-Story Boss Throne Room (z = -98 to -112, 24m x 14m) sealed behind compact locked Sanctum Gate
	cit.add_child(_factory.create_wall_segment(Vector3(cx - 7.5, cy, -98.0), Vector3(11.0, 12.0, 2.2), true))
	cit.add_child(_factory.create_wall_segment(Vector3(cx + 7.5, cy, -98.0), Vector3(11.0, 12.0, 2.2), true))
	var sanctum_gate := CastleGateInteractable.new()
	sanctum_gate.gate_title = "Sanctum Gate"
	sanctum_gate.requires_key = true
	sanctum_gate.position = Vector3(cx, cy, -98.0)
	cit.add_child(sanctum_gate)
	_factory._add_solid_box(cit, Vector3(4.5, 6.5, 2.2), Vector3(cx, cy + 9.25, -98.0), maze_mat)
	cit.add_child(_factory.create_wall_segment(Vector3(cx - 12.0, cy, -105.0), Vector3(2.2, 12.0, 14.0), false))
	cit.add_child(_factory.create_wall_segment(Vector3(cx + 12.0, cy, -105.0), Vector3(2.2, 12.0, 14.0), false))
	cit.add_child(_factory.create_wall_segment(Vector3(cx, cy, -112.0), Vector3(24.0, 12.0, 2.2), true))
	cit.add_child(_factory.create_watchtower(Vector3(cx - 12.0, cy, -112.0), 3.6, 18.0))
	cit.add_child(_factory.create_watchtower(Vector3(cx + 12.0, cy, -112.0), 3.6, 18.0))
	_add_dungeon_roof(cit, Vector3(cx, cy + 13.5, -105.0), Vector3(25.0, 0.9, 15.0))
	# 2nd-Floor Boss Arena Deck (y = cy + 6.4) leaving stairwell openings on left & right (x = -8..-5.5 and +5.5..+8)
	_add_dungeon_roof(cit, Vector3(cx, cy + 6.15, -105.0), Vector3(11.0, 0.5, 14.0))
	_add_dungeon_roof(cit, Vector3(cx, cy + 6.15, -109.5), Vector3(24.0, 0.5, 5.0))
	# Cobblestones on 2nd-floor Boss Sanctum & Skybridge
	for sz: float in [-84.0, -88.0, -92.0, -96.0, -100.0, -104.0, -108.0]:
		for sx: float in [-4.0, 0.0, 4.0]:
			cob_std_xforms.append(Transform3D(Basis.IDENTITY, Vector3(cx + sx, cy + 6.42, sz)))
	# Parapet railings along 2nd-floor Boss Sanctum inner stairwell edges
	_factory._add_solid_box(cit, Vector3(0.35, 1.2, 8.5), Vector3(cx - 5.4, cy + 7.0, -103.0), _factory._dark_stone_mat)
	_factory._add_solid_box(cit, Vector3(0.35, 1.2, 8.5), Vector3(cx + 5.4, cy + 7.0, -103.0), _factory._dark_stone_mat)
	cit.add_child(_factory.create_stone_stair(Vector3(cx - 7.6, cy, -100.0), 0.0, 1.0))
	cit.add_child(_factory.create_stone_stair(Vector3(cx + 6.0, cy, -100.0), 0.0, 1.0))
	# 2nd-floor Boss Sanctum Columns, Braziers, Banners & Chests
	for bz: float in [-101.0, -108.5]:
		_place_glb(cit, "res://assets/models/dungeon/Column.glb", Vector3(cx - 4.6, cy + 6.4, bz), Vector3(1.0, 1.75, 1.0), 0.0)
		_factory._add_cyl_col(cit, 0.85, 7.0, Vector3(cx - 4.6, cy + 9.9, bz))
		_place_glb(cit, "res://assets/models/dungeon/Column.glb", Vector3(cx + 4.6, cy + 6.4, bz), Vector3(1.0, 1.75, 1.0), 0.0)
		_factory._add_cyl_col(cit, 0.85, 7.0, Vector3(cx + 4.6, cy + 9.9, bz))
	_place_glb(citd, "res://assets/models/dungeon/Banner_wall.glb", Vector3(cx - 6.0, cy + 9.5, -110.8), Vector3.ONE * 1.6, 0.0)
	_place_glb(citd, "res://assets/models/dungeon/Banner_wall.glb", Vector3(cx + 6.0, cy + 9.5, -110.8), Vector3.ONE * 1.6, 0.0)
	citd.add_child(_factory.create_brazier(Vector3(cx - 4.8, cy + 6.4, -103.0), true))
	citd.add_child(_factory.create_brazier(Vector3(cx + 4.8, cy + 6.4, -103.0), true))
	citd.add_child(_factory.create_loot_chest(Vector3(cx - 9.5, cy + 6.4, -110.0)))
	citd.add_child(_factory.create_loot_chest(Vector3(cx + 9.5, cy + 6.4, -110.0)))
	for tz: float in [-100.0, -104.0, -108.0]:
		for tx: float in [-8.0, -4.0, 0.0, 4.0, 8.0]:
			cob_std_xforms.append(Transform3D(Basis.IDENTITY, Vector3(cx + tx, cy + 0.08, tz)))
	_place_glb(citd, "res://assets/models/f16/glb/SM_F16_Fireplace_Hooded_Stone.glb", Vector3(cx, cy, -110.8), Vector3.ONE * 1.35, 0.0)
	_factory._add_box_col(cit, Vector3(3.0, 4.0, 1.5), Vector3(cx, cy + 2.0, -110.2))
	_place_glb(citd, "res://assets/models/f16/glb/SM_F16_Rack_Spears_Wall.glb", Vector3(cx - 5.5, cy, -110.85), Vector3.ONE, 0.0)
	_place_glb(citd, "res://assets/models/f16/glb/SM_F16_Rack_Spears_Wall.glb", Vector3(cx + 5.5, cy, -110.85), Vector3.ONE, 0.0)
	_place_glb(citd, "res://assets/models/f16/glb/SM_F16_Shield_Heater_Arms.glb", Vector3(cx - 2.5, cy + 3.4, -110.85), Vector3.ONE * 1.4, 0.0)
	_place_glb(citd, "res://assets/models/f16/glb/SM_F16_Shield_Heater_Arms.glb", Vector3(cx + 2.5, cy + 3.4, -110.85), Vector3.ONE * 1.4, 0.0)
	citd.add_child(_factory.create_brazier(Vector3(cx - 6.5, cy, -102.0), true))
	citd.add_child(_factory.create_brazier(Vector3(cx + 6.5, cy, -102.0), true))
	citd.add_child(_factory.create_loot_chest(Vector3(cx - 9.5, cy, -109.0)))
	citd.add_child(_factory.create_loot_chest(Vector3(cx + 9.5, cy, -109.0)))

	_batch_glb_multimesh(cit, "CitadelCobblesStdMM", "res://assets/models/f16/glb/SM_F16_Ground_Cobbles_4m.glb", cob_std_xforms, 100.0, true)
	_batch_glb_multimesh(cit, "CitadelCobblesTrackMM", "res://assets/models/f16/glb/SM_F16_Ground_Cobbles_Cart_Track_4m.glb", cob_track_xforms, 100.0, true)
	_batch_glb_multimesh(cit, "CitadelCobblesMudMM", "res://assets/models/f16/glb/SM_F16_Ground_Cobbles_Muddy_4m.glb", cob_mud_xforms, 100.0, true)

	var bp := Vector3(cx, cy + 6.65, -105.5)
	if not _generated_root.has_node("BossSpawnPoint"):
		var bm := Marker3D.new(); bm.name = "BossSpawnPoint"; bm.position = bp; _generated_root.add_child(bm)
	return bp


func _add_spike_trap(parent: Node3D, pos: Vector3, phase: float = 0.0) -> void:
	var trap := SpikeTrap.new()
	trap.position = pos
	trap.phase_offset = phase
	parent.add_child(trap)


func _batch_glb_multimesh(parent: Node3D, mname: String, path: String, xforms: Array[Transform3D], vis_end: float, no_shadow: bool) -> void:
	if xforms.is_empty():
		return
	var packed := _load_glb_cached(path)
	if not packed:
		return
	var mesh := _factory._extract_first_mesh(packed)
	if not mesh:
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	_commit_mm(parent, mname, mm, xforms, vis_end, no_shadow)


func _add_dungeon_roof(parent: Node3D, pos: Vector3, sz: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new(); bm.size = sz
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.12, 0.12, 0.13); mat.roughness = 0.94
	bm.material = mat; mi.mesh = bm; mi.position = pos
	parent.add_child(mi)
	var sb := StaticBody3D.new(); var cs := CollisionShape3D.new()
	var b := BoxShape3D.new(); b.size = sz
	cs.shape = b; cs.position = pos; sb.add_child(cs); parent.add_child(sb)


func _build_wilderness() -> void:
	var wild := Node3D.new(); wild.name = "Wilderness"; _generated_root.add_child(wild)
	var tree_mesh := _factory.create_pine_tree_mesh()
	var rock_mesh := _factory.create_rock_mesh()
	var grass_mesh := _factory.create_grass_tuft_mesh()

	# 4x4 spatial chunks so visibility_range_end is evaluated per-chunk (never hides distant map corners)
	var chunks := 4
	var chunk_sz := map_size / float(chunks)
	var t_buckets: Dictionary = {}
	var r_buckets: Dictionary = {}
	var g_buckets: Dictionary = {}
	var half := map_size * 0.48
	var attempts := 0
	var placed_trees := 0

	while placed_trees < tree_count and attempts < tree_count * 6:
		attempts += 1
		var x := _rng.randf_range(-half, half); var z := _rng.randf_range(-half, half)
		if _is_excluded(x, z): continue
		var y := get_height_at(x, z); var sc := _rng.randf_range(0.78, 1.50)
		var key := _chunk_key(x, z, chunk_sz, chunks)
		if not t_buckets.has(key): t_buckets[key] = []
		(t_buckets[key] as Array).append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * sc), Vector3(x, y - 0.28, z)))
		placed_trees += 1
		var sb := StaticBody3D.new(); var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new(); cyl.radius = 0.32 * sc; cyl.height = 2.8 * sc
		cs.shape = cyl; cs.position = Vector3(x, y + 1.4 * sc, z); sb.add_child(cs); wild.add_child(sb)

	for i: int in range(380):
		var x := _rng.randf_range(-half, half); var z := _rng.randf_range(-half, half)
		if _is_excluded(x, z): continue
		var sc := _rng.randf_range(0.55, 1.65)
		var key := _chunk_key(x, z, chunk_sz, chunks)
		if not r_buckets.has(key): r_buckets[key] = []
		(r_buckets[key] as Array).append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(sc * 1.2, sc * 0.75, sc)), Vector3(x, get_height_at(x, z) - 0.18, z)))

	for i: int in range(700):
		var x := _rng.randf_range(-half, half); var z := _rng.randf_range(-half, half)
		if _is_excluded(x, z): continue
		var key := _chunk_key(x, z, chunk_sz, chunks)
		if not g_buckets.has(key): g_buckets[key] = []
		(g_buckets[key] as Array).append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU), Vector3(x, get_height_at(x, z) - 0.05, z)))

	_commit_chunked_mm(wild, "ForestTrees", tree_mesh, t_buckets, chunk_sz, chunks, 195.0, false)
	_commit_chunked_mm(wild, "Boulders", rock_mesh, r_buckets, chunk_sz, chunks, 150.0, false)
	_commit_chunked_mm(wild, "Grass", grass_mesh, g_buckets, chunk_sz, chunks, 85.0, true)


func _chunk_key(x: float, z: float, chunk_sz: float, chunks: int) -> Vector2i:
	var half := map_size * 0.5
	var cx := clampi(int((x + half) / chunk_sz), 0, chunks - 1)
	var cz := clampi(int((z + half) / chunk_sz), 0, chunks - 1)
	return Vector2i(cx, cz)


func _commit_chunked_mm(parent: Node3D, prefix: String, mesh: Mesh, buckets: Dictionary, chunk_sz: float, _chunks: int, vis_end: float, no_shadow: bool) -> void:
	var half := map_size * 0.5
	for key: Vector2i in buckets.keys():
		var arr: Array = buckets[key]
		if arr.is_empty():
			continue
		var center := Vector3(-half + (float(key.x) + 0.5) * chunk_sz, 0.0, -half + (float(key.y) + 0.5) * chunk_sz)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = arr.size()
		for i: int in range(arr.size()):
			var xf: Transform3D = arr[i]
			xf.origin -= center
			mm.set_instance_transform(i, xf)
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "%s_%d_%d" % [prefix, key.x, key.y]
		mmi.multimesh = mm
		mmi.position = center
		mmi.visibility_range_end = vis_end
		mmi.visibility_range_end_margin = 18.0
		if no_shadow:
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mmi)


func _commit_mm(parent: Node3D, mname: String, mm: MultiMesh, xforms: Array[Transform3D], vis_end: float = 110.0, no_shadow: bool = false) -> void:
	mm.instance_count = xforms.size()
	for i: int in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new(); mmi.name = mname; mmi.multimesh = mm
	mmi.visibility_range_end = vis_end
	mmi.visibility_range_end_margin = 12.0
	if no_shadow:
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mmi)


func _is_excluded(x: float, z: float) -> bool:
	var p := Vector2(x, z)
	for poi: Vector2 in [VILLAGE_POS, CAMP_E_POS, CAMP_SE_POS, CAMP_NE_POS, HAMLET_W_POS, HAMLET_SW_POS, FORT_W_POS, FORT_E_POS, CRYPT_POS, OUTPOST_S_POS, WATCH_CROSS_POS, RUINS_SW_POS, SHRINE_N_POS, TOWER_NW_POS]:
		if p.distance_to(poi) < 17.0: return true
	if x > CASTLE_POS.x - 42.0 and x < CASTLE_POS.x + 48.0 and z < -34.0 and z > -118.0: return true
	if absf(z - (14.0 + sin(x * 0.05) * 6.0)) < 6.0: return true
	if _dist_to_segment(p, VILLAGE_POS, Vector2(0.0, -38.0)) < 6.5: return true
	if _dist_to_segment(p, VILLAGE_POS, CAMP_E_POS) < 5.5: return true
	return false


func _load_glb_cached(path: String) -> PackedScene:
	if _glb_cache.has(path):
		return _glb_cache[path] as PackedScene
	if not ResourceLoader.exists(path):
		return null
	var packed := load(path) as PackedScene
	_glb_cache[path] = packed
	return packed


func _place_glb(parent: Node3D, path: String, pos: Vector3, sc: Vector3, rot_y_deg: float) -> void:
	var packed := _load_glb_cached(path)
	if not packed:
		return
	var inst := packed.instantiate() as Node3D
	inst.position = pos
	inst.scale = sc
	inst.rotation_degrees.y = rot_y_deg
	var no_shadow := ("Hay" in path or "Bush" in path or "Skull" in path)
	_factory._apply_mesh_cull(inst, 70.0, no_shadow)
	parent.add_child(inst)


func _spawn_enemies_and_boss(boss_spawn: Vector3) -> void:
	var enemy_packed := load("res://scenes/enemy.tscn") as PackedScene
	if not enemy_packed:
		return

	for i: int in range(_enemy_spawn_points.size()):
		var e := enemy_packed.instantiate()
		var is_mage := (i % 3 == 1)
		e.enemy_name = "Dark Wizard" if is_mage else "Castle Knight"
		e.enemy_style = "wizard" if is_mage else "knight"
		e.max_hp = 75.0 if is_mage else 90.0
		e.position = _enemy_spawn_points[i]
		_generated_root.add_child(e)

	var boss := enemy_packed.instantiate()
	boss.enemy_name = "Dread Lord Malakor"
	boss.enemy_style = "knight"
	boss.is_boss = true
	boss.is_final_boss = true
	boss.max_hp = 420.0
	boss.attack_damage = 28.0
	boss.chase_speed = 5.0
	boss.detect_range = 16.0
	boss.gold_reward = 300
	boss.position = boss_spawn
	_generated_root.add_child(boss)
