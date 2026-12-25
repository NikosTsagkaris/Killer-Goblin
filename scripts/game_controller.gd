extends Node3D

## Coordinates music looping, SFX, Procedural WorldGenerator integration,
## Village NPCs, Camp & Castle Enemies/Boss, Quests, Save/Load, and Graphics Settings.

const ENEMY_SCENE := preload("res://scenes/enemy.tscn")
const SAVE_PATH := "user://savegame.json"
const SETTINGS_PATH := "user://settings.json"

@onready var player: CharacterBody3D = $Player
@onready var music_player: AudioStreamPlayer = $MusicPlayer
@onready var hud: CanvasLayer = $HUD
@onready var world_gen: WorldGenerator = $NavigationRegion3D/WorldGenerator
@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var sun_light: DirectionalLight3D = $DirectionalLight3D

var difficulty: String = "normal"
var active_slot: int = 1
var sfx: SfxManager

var _player_spawn := Vector3(0, 0.3, 25)
var _boss_spawn := Vector3(0, 12.2, -83)
var _camp_spawns: Array[Vector3] = []

var _guards_killed: int = 0
var _boss_killed: bool = false
var _cheat_ngt_held: bool = false
var _quest_npcs: Dictionary = {}
var _play_time: float = 0.0

var _quest_relics_accepted: bool = false
var _relics_collected: int = 0
var _quest_relics_done: bool = false
var _quest_ramparts_accepted: bool = false
var _quest_ramparts_done: bool = false
var _quest_plunder_accepted: bool = false
var _chests_opened: int = 0
var _quest_plunder_done: bool = false
var _opened_keys: Array[String] = []
var _slain_keys: Array[String] = []
var _ambient_wind: AudioStreamPlayer
var _ambient_river: AudioStreamPlayer
var _opening_cam: Camera3D = null
var _opening_tw: Tween = null
var _opening_active: bool = false


func _ready() -> void:
	if music_player and music_player.stream:
		music_player.process_mode = Node.PROCESS_MODE_ALWAYS
		if music_player.stream is AudioStreamMP3:
			(music_player.stream as AudioStreamMP3).loop = true
		if not music_player.playing:
			music_player.play()

	sfx = SfxManager.new()
	add_child(sfx)
	player.sfx = sfx
	_setup_ambient_audio()

	if world_gen:
		var p_node := world_gen.get_node_or_null("GeneratedWorld/PlayerSpawnPoint") as Marker3D
		if p_node:
			_player_spawn = p_node.global_position
		var b_node := world_gen.get_node_or_null("GeneratedWorld/BossSpawnPoint") as Marker3D
		if b_node:
			_boss_spawn = b_node.global_position
		var g_cont := world_gen.get_node_or_null("GeneratedWorld/GoblinSpawnPoints")
		if g_cont:
			for c: Node in g_cont.get_children():
				if c is Marker3D:
					_camp_spawns.append((c as Marker3D).global_position)
		player.global_position = _player_spawn
		player._spawn_pos = _player_spawn

	_spawn_village_npcs_and_relics()
	_load_settings()

	if hud and hud.has_method("bind_game"):
		hud.bind_game(self, player, music_player)
	_update_quest_text()


# Track play time, river ambient volume, and N+G+T cheat key combo
func _process(delta: float) -> void:
	if player.gameplay_active and not _boss_killed:
		_play_time += delta
	if _ambient_river and player:
		var dist_river := absf(player.global_position.z - 14.0)
		var t := clampf(1.0 - dist_river / 38.0, 0.0, 1.0)
		_ambient_river.volume_db = -60.0 if t <= 0.01 else lerpf(-34.0, -14.0, t)
	# Guard debug cheat combo so it is disabled in exported release builds
	if OS.is_debug_build():
		var ngt_down := Input.is_key_pressed(KEY_N) and Input.is_key_pressed(KEY_G) and Input.is_key_pressed(KEY_T)
		if ngt_down and not _cheat_ngt_held:
			_cheat_ngt_held = true
			_cheat_clear_all_mobs()
		elif not ngt_down:
			_cheat_ngt_held = false


# Remove all non-boss mobs from the scene when N+G+T is pressed simultaneously
func _cheat_clear_all_mobs() -> void:
	var removed := 0
	for e: Node in get_tree().get_nodes_in_group("enemies"):
		if is_instance_valid(e) and e.get("is_final_boss") != true:
			e.queue_free()
			removed += 1
	if hud and hud.has_method("show_dialogue"):
		hud.show_dialogue("CHEAT [NGT]", "Removed %d mobs from the world." % removed)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if player and player.gameplay_active:
			save_game(active_slot)


func start_new_game(diff: String = "normal", slot: int = 1) -> void:
	difficulty = diff
	active_slot = clampi(slot, 1, 3)
	player.difficulty = diff
	_spawn_enemies()
	_apply_difficulty_to_existing_enemies()
	player.gameplay_active = true
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _unhandled_input(event: InputEvent) -> void:
	if _opening_active:
		if (event is InputEventKey and event.pressed and (event.keycode == KEY_SPACE or event.keycode == KEY_ESCAPE or event.keycode == KEY_ENTER)) or (event is InputEventMouseButton and event.pressed) or (event is InputEventJoypadButton and event.pressed):
			_end_opening_cinematic()


func play_opening_cinematic() -> void:
	if _opening_active:
		return
	_opening_active = true
	player.gameplay_active = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var cam := Camera3D.new()
	cam.fov = 58.0
	add_child(cam)
	_opening_cam = cam
	var p1 := Vector3(-16.0, 22.0, 10.0)
	var p2 := Vector3(10.0, 12.0, 38.0)
	var p3 := _player_spawn + Vector3(0.0, 2.8, 5.2)
	var look_citadel := Vector3(0.0, 15.0, -76.0)
	var look_hero := _player_spawn + Vector3(0.0, 1.4, 0.0)

	cam.global_position = p1
	cam.look_at(look_citadel, Vector3.UP)
	cam.current = true

	if hud and hud.has_method("show_opening_cinematic"):
		hud.show_opening_cinematic(_end_opening_cinematic)

	var tw := create_tween()
	_opening_tw = tw
	tw.tween_property(cam, "global_position", p2, 6.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.parallel().tween_method(func(t: float) -> void:
		if is_instance_valid(cam):
			cam.look_at(look_citadel.lerp(look_hero, t), Vector3.UP)
	, 0.0, 1.0, 6.0)
	tw.tween_property(cam, "global_position", p3, 6.2).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_method(func(_t: float) -> void:
		if is_instance_valid(cam):
			cam.look_at(look_hero, Vector3.UP)
	, 0.0, 1.0, 6.2)
	tw.tween_callback(_end_opening_cinematic)


func _end_opening_cinematic() -> void:
	if not _opening_active:
		return
	_opening_active = false
	if _opening_tw and _opening_tw.is_running():
		_opening_tw.kill()
	if is_instance_valid(_opening_cam):
		_opening_cam.queue_free()
		_opening_cam = null
	var p_cam := player.get_node_or_null("CameraPivot/SpringArm3D/Camera3D") as Camera3D
	if p_cam:
		p_cam.current = true
	if hud and hud.has_method("hide_opening_cinematic"):
		hud.hide_opening_cinematic()
	player.gameplay_active = true
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func continue_saved_game(diff: String = "normal", slot: int = 1) -> void:
	difficulty = diff
	active_slot = clampi(slot, 1, 3)
	player.difficulty = diff
	_spawn_enemies()
	_apply_difficulty_to_existing_enemies()
	_load_save(active_slot)
	player.gameplay_active = true
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _apply_difficulty_to_existing_enemies() -> void:
	var hp_mult := 1.0
	var dmg_mult := 1.0
	var gold_mult := 1.0
	if difficulty == "easy":
		hp_mult = 0.7; dmg_mult = 0.65
	elif difficulty == "hard":
		hp_mult = 1.45; dmg_mult = 1.5; gold_mult = 1.5
	for e: Node in get_tree().get_nodes_in_group("enemies"):
		e.max_hp = e.max_hp * hp_mult
		e.hp = e.max_hp
		e.attack_damage = e.attack_damage * dmg_mult
		e.gold_reward = int(round(float(e.gold_reward) * gold_mult))
		if e.has_method("_update_hp_bar"):
			e._update_hp_bar()


func get_slot_path(slot: int) -> String:
	return "user://save_slot_%d.json" % clampi(slot, 1, 3)


func delete_slot(slot: int) -> void:
	var p := get_slot_path(slot)
	if FileAccess.file_exists(p):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	if slot == 1 and FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))


func has_save_file() -> bool:
	for s: int in range(1, 4):
		if FileAccess.file_exists(get_slot_path(s)):
			return true
	return FileAccess.file_exists(SAVE_PATH)


func get_slot_summary(slot: int) -> Dictionary:
	var p := get_slot_path(slot)
	if not FileAccess.file_exists(p) and slot == 1 and FileAccess.file_exists(SAVE_PATH):
		p = SAVE_PATH
	if not FileAccess.file_exists(p):
		return {"exists": false}
	var f := FileAccess.open(p, FileAccess.READ)
	if not f:
		return {"exists": false}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		var d := parsed as Dictionary
		return {
			"exists": true,
			"gold": int(d.get("gold", 0)),
			"guards_killed": int(d.get("guards_killed", 0)),
			"boss_killed": bool(d.get("boss_killed", false)),
			"play_time": float(d.get("play_time", 0.0)),
			"saved_at": str(d.get("saved_at", "")),
		}
	return {"exists": false}


func save_game(slot: int = -1) -> void:
	if slot >= 1 and slot <= 3:
		active_slot = slot
	var f := FileAccess.open(get_slot_path(active_slot), FileAccess.WRITE)
	if f:
		var p_pos := player.global_position
		f.store_string(JSON.stringify({
			"saved_at": Time.get_datetime_string_from_system(false, true),
			"gold": player.gold,
			"level": player.level,
			"xp": player.xp,
			"shop_dmg_lv": player.shop_dmg_lv,
			"shop_armor_lv": player.shop_armor_lv,
			"shop_stamina_lv": player.shop_stamina_lv,
			"bonus_damage": player.bonus_damage,
			"max_hp": player.max_hp,
			"hp": player.hp,
			"max_stamina": player.max_stamina,
			"stamina_regen": player.stamina_regen,
			"pos": [p_pos.x, p_pos.y, p_pos.z],
			"guards_killed": _guards_killed,
			"boss_killed": _boss_killed,
			"play_time": _play_time,
			"q_relics_acc": _quest_relics_accepted,
			"relics_col": _relics_collected,
			"q_relics_done": _quest_relics_done,
			"q_ramp_acc": _quest_ramparts_accepted,
			"q_ramp_done": _quest_ramparts_done,
			"q_plunder_acc": _quest_plunder_accepted,
			"chests_open": _chests_opened,
			"q_plunder_done": _quest_plunder_done,
			"opened_keys": _opened_keys,
			"slain_keys": _slain_keys,
			"has_sanctum_key": bool(player.get_meta("has_sanctum_key", false)),
			"opened_gates": player.get_meta("opened_gates", []),
		}))
		f.close()


func _load_save(slot: int = -1) -> void:
	var target_slot := active_slot if slot < 1 else clampi(slot, 1, 3)
	var p := get_slot_path(target_slot)
	if not FileAccess.file_exists(p) and target_slot == 1 and FileAccess.file_exists(SAVE_PATH):
		p = SAVE_PATH
	if not FileAccess.file_exists(p):
		return
	var f := FileAccess.open(p, FileAccess.READ)
	if not f:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		var d := parsed as Dictionary
		player.gold = int(d.get("gold", 0))
		player.level = clampi(int(d.get("level", 1)), 1, 10)
		player.xp = maxi(0, int(d.get("xp", 0)))
		player.shop_dmg_lv = clampi(int(d.get("shop_dmg_lv", 0)), 0, 5)
		player.shop_armor_lv = clampi(int(d.get("shop_armor_lv", 0)), 0, 5)
		player.shop_stamina_lv = clampi(int(d.get("shop_stamina_lv", 0)), 0, 5)
		player.bonus_damage = float(d.get("bonus_damage", 0.0))
		player.max_hp = float(d.get("max_hp", 100.0))
		player.hp = clampf(float(d.get("hp", player.max_hp)), 1.0, player.max_hp)
		player.max_stamina = float(d.get("max_stamina", 100.0))
		player.stamina = player.max_stamina
		player.stamina_regen = float(d.get("stamina_regen", 18.0))
		if d.has("pos") and d["pos"] is Array and (d["pos"] as Array).size() == 3:
			var arr := d["pos"] as Array
			player.global_position = Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
		_guards_killed = int(d.get("guards_killed", 0))
		_boss_killed = bool(d.get("boss_killed", false))
		_play_time = float(d.get("play_time", 0.0))
		_quest_relics_accepted = bool(d.get("q_relics_acc", false))
		_relics_collected = int(d.get("relics_col", 0))
		_quest_relics_done = bool(d.get("q_relics_done", false))
		_quest_ramparts_accepted = bool(d.get("q_ramp_acc", false))
		_quest_ramparts_done = bool(d.get("q_ramp_done", false))
		_quest_plunder_accepted = bool(d.get("q_plunder_acc", false))
		player.set_meta("has_sanctum_key", bool(d.get("has_sanctum_key", false)))
		player.set_meta("opened_gates", d.get("opened_gates", []))
		_chests_opened = int(d.get("chests_open", 0))
		_quest_plunder_done = bool(d.get("q_plunder_done", false))
		_opened_keys.clear()
		for k: Variant in d.get("opened_keys", []):
			_opened_keys.append(str(k))
		_slain_keys.clear()
		for k: Variant in d.get("slain_keys", []):
			_slain_keys.append(str(k))
		_apply_loaded_world_state()
		player._emit_stats()
		_update_quest_text()


func _entity_key(prefix: String, pos: Vector3) -> String:
	return "%s_%d_%d" % [prefix, int(round(pos.x)), int(round(pos.z))]


func _apply_loaded_world_state() -> void:
	for obj: Node in get_tree().get_nodes_in_group("interactables"):
		if obj is Node3D:
			var k := _entity_key(str(obj.get("kind")), (obj as Node3D).global_position)
			if _opened_keys.has(k):
				obj.set("opened", true)
				if str(obj.get("kind")) == "relic":
					(obj as Node3D).visible = false
	for e: Node in get_tree().get_nodes_in_group("enemies"):
		if e is Node3D:
			var k := _entity_key(str(e.get("enemy_name")), (e as Node3D).global_position)
			if _slain_keys.has(k):
				e.queue_free()


func save_settings(music_vol: float, sfx_vol: float, sens: float, fullscreen: bool, font_sz: int = 16, muted: bool = false, gfx_quality: int = 1) -> void:
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({
			"music_vol": music_vol, "sfx_vol": sfx_vol, "sens": sens,
			"fullscreen": fullscreen, "font_sz": font_sz, "muted": muted, "gfx": gfx_quality
		}))
		f.close()
	_apply_settings(music_vol, sfx_vol, sens, fullscreen, muted, gfx_quality)


func _load_settings() -> void:
	if not FileAccess.file_exists(SETTINGS_PATH):
		_apply_settings(0.8, 0.9, 0.25, false, false, 1)
		return
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.READ)
	if not f:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		var d := parsed as Dictionary
		_apply_settings(
			float(d.get("music_vol", 0.8)),
			float(d.get("sfx_vol", 0.9)),
			float(d.get("sens", 0.25)),
			bool(d.get("fullscreen", false)),
			bool(d.get("muted", false)),
			int(d.get("gfx", 1))
		)


func _apply_settings(music_vol: float, sfx_vol: float, sens: float, fullscreen: bool, muted: bool = false, gfx_quality: int = 1) -> void:
	if music_player:
		music_player.volume_db = -80.0 if muted else (linear_to_db(maxf(0.001, music_vol)) - 4.0)
		music_player.stream_paused = muted
	if player:
		player.mouse_sensitivity = sens
	if sfx:
		for p: Node in sfx.get_children():
			if p is AudioStreamPlayer:
				(p as AudioStreamPlayer).volume_db = -80.0 if muted else linear_to_db(maxf(0.001, sfx_vol))
	if _ambient_wind:
		_ambient_wind.stream_paused = muted
		_ambient_wind.volume_db = -80.0 if muted else (linear_to_db(maxf(0.001, sfx_vol)) - 16.0)
	if _ambient_river:
		_ambient_river.stream_paused = muted
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)

	# Graphics Quality Presets: 0 = Low (Max FPS), 1 = Medium (Balanced), 2 = High (AAA)
	var vp := get_viewport()
	if gfx_quality == 0:
		if sun_light:
			sun_light.shadow_enabled = false
		if world_env and world_env.environment:
			var env := world_env.environment
			env.ssao_enabled = false
			env.ssil_enabled = false
			env.volumetric_fog_enabled = false
			env.glow_enabled = false
			env.fog_enabled = false
		if vp:
			vp.scaling_3d_scale = 0.75
			vp.msaa_3d = Viewport.MSAA_DISABLED
	elif gfx_quality == 1:
		if sun_light:
			sun_light.shadow_enabled = true
			sun_light.directional_shadow_max_distance = 95.0
		if world_env and world_env.environment:
			var env := world_env.environment
			env.ssao_enabled = true
			env.ssil_enabled = false
			env.volumetric_fog_enabled = false
			env.glow_enabled = true
			env.fog_enabled = true
		if vp:
			vp.scaling_3d_scale = 0.90
			vp.msaa_3d = Viewport.MSAA_DISABLED
	else:
		if sun_light:
			sun_light.shadow_enabled = true
			sun_light.directional_shadow_max_distance = 180.0
		if world_env and world_env.environment:
			var env := world_env.environment
			env.ssao_enabled = true
			env.ssil_enabled = true
			env.volumetric_fog_enabled = true
			env.glow_enabled = true
			env.fog_enabled = true
		if vp:
			vp.scaling_3d_scale = 1.0
			vp.msaa_3d = Viewport.MSAA_2X


# Spawn all camp raiders, road/castle guards, and the Final Boss
func _spawn_enemies() -> void:
	# Spawn varied raiders at Camp markers
	var camp_styles := ["knight", "wizard", "berserker", "necromancer", "juggernaut"]
	var camp_names := ["Camp Knight", "Camp Warlock", "Crimson Berserker", "Plague Necromancer", "Iron Juggernaut"]
	for i: int in range(_camp_spawns.size()):
		var e := ENEMY_SCENE.instantiate()
		var st_idx := i % camp_styles.size()
		e.enemy_name = camp_names[st_idx]
		e.enemy_style = camp_styles[st_idx]
		e.max_hp = 145.0 if e.enemy_style == "juggernaut" else (75.0 if e.enemy_style == "wizard" or e.enemy_style == "necromancer" else 90.0)
		e.attack_damage = 22.0 if e.enemy_style == "juggernaut" else (18.0 if e.enemy_style == "berserker" else 14.0)
		e.position = _camp_spawns[i]
		e.died.connect(_on_enemy_died)
		add_child(e)

	# Long Road North, Frontier Outposts, Courtyard & Dungeon Guards
	var road_coords := [
		{"x": -4.0, "z": 116.0, "name": "Road Berserker", "style": "berserker", "hp": 85.0},
		{"x": -18.0, "z": 92.0, "name": "Outpost Juggernaut", "style": "juggernaut", "hp": 165.0},
		{"x": -14.0, "z": 86.0, "name": "Outpost Necromancer", "style": "necromancer", "hp": 85.0},
		{"x": 4.0, "z": 72.0, "name": "Highroad Knight", "style": "knight", "hp": 95.0},
		{"x": 28.0, "z": 56.0, "name": "Crossroads Berserker", "style": "berserker", "hp": 95.0},
		{"x": 24.0, "z": 50.0, "name": "Crossroads Warlock", "style": "wizard", "hp": 80.0},
		{"x": -2.5, "z": 24.0, "name": "Bridge Juggernaut", "style": "juggernaut", "hp": 170.0},
		{"x": 4.0, "z": 0.0, "name": "Northroad Necromancer", "style": "necromancer", "hp": 90.0},
		{"x": -120.0, "z": 18.0, "name": "River Ruins Skeleton", "style": "skeleton", "hp": 95.0},
		{"x": -116.0, "z": 14.0, "name": "Ruins Skeleton Warrior", "style": "skeleton", "hp": 95.0},
		{"x": -46.0, "z": -52.0, "name": "Crypt Skeleton Guard", "style": "skeleton", "hp": 100.0},
		{"x": -42.0, "z": -48.0, "name": "Crypt Bone Warrior", "style": "skeleton", "hp": 100.0},
		{"x": 62.0, "z": -128.0, "name": "Shrine Necromancer", "style": "necromancer", "hp": 105.0},
		{"x": 58.0, "z": -124.0, "name": "Shrine Skeleton", "style": "skeleton", "hp": 105.0},
		{"x": -115.0, "z": -110.0, "name": "Bastion Juggernaut", "style": "juggernaut", "hp": 180.0},
		{"x": -3.0, "z": -18.0, "name": "Road Knight", "style": "knight"},
		{"x": 3.0, "z": -34.0, "name": "Road Sorcerer", "style": "wizard"},
		{"x": -7.5, "z": -56.0, "name": "Courtyard Knight", "style": "knight"},
		{"x": 7.5, "z": -56.0, "name": "Courtyard Berserker", "style": "berserker", "hp": 105.0},
		{"x": -6.0, "z": -70.0, "name": "Gatehouse Juggernaut", "style": "juggernaut", "hp": 160.0},
		{"x": 6.0, "z": -70.0, "name": "Gatehouse Necromancer", "style": "necromancer", "hp": 95.0},
		{"x": -21.5, "z": -58.0, "y": 16.55, "name": "West Rampart Archer", "style": "wizard"},
		{"x": 21.5, "z": -58.0, "y": 16.55, "name": "East Rampart Knight", "style": "knight"},
		{"x": -14.0, "z": -78.0, "y": 16.55, "name": "Inner Wall Warden", "style": "knight"},
		{"x": -3.2, "z": -84.0, "name": "Dungeon Berserker", "style": "berserker", "hp": 110.0},
		{"x": 3.2, "z": -88.0, "name": "Dungeon Necromancer", "style": "necromancer", "hp": 100.0},
		{"x": 0.0, "z": -94.0, "name": "Dungeon Juggernaut", "style": "juggernaut", "hp": 175.0},
		# West Courtyard Barracks & East Courtyard Maze
		{"x": -12.5, "z": -54.0, "name": "Barracks Knight", "style": "knight", "hp": 105.0},
		{"x": -16.5, "z": -63.0, "name": "Armory Berserker", "style": "berserker", "hp": 115.0},
		{"x": 12.0, "z": -52.5, "name": "Labyrinth Skeleton", "style": "skeleton", "hp": 105.0},
		{"x": 17.5, "z": -57.5, "name": "Maze Necromancer", "style": "necromancer", "hp": 100.0},
		{"x": 12.5, "z": -67.5, "name": "Maze Juggernaut", "style": "juggernaut", "hp": 175.0},
		# East Grand Wing (Banquet Hall, Cloister, Armory & 2nd-Floor Terrace)
		{"x": 27.5, "z": -48.5, "name": "Banquet Knight", "style": "knight", "hp": 110.0},
		{"x": 38.5, "z": -46.5, "name": "Banquet Warlock", "style": "wizard", "hp": 100.0},
		{"x": 35.0, "z": -56.0, "name": "East Cloister Berserker", "style": "berserker", "hp": 115.0},
		{"x": 27.0, "z": -62.0, "name": "East Cloister Skeleton", "style": "skeleton", "hp": 110.0},
		{"x": 38.0, "z": -72.0, "name": "East Armory Juggernaut", "style": "juggernaut", "hp": 185.0},
		{"x": 28.0, "z": -82.0, "name": "East Vault Necromancer", "style": "necromancer", "hp": 105.0},
		{"x": 36.0, "z": -94.0, "name": "East Vault Knight", "style": "knight", "hp": 120.0},
		{"x": 33.0, "z": -86.0, "y": 16.55, "name": "East Terrace Warlock", "style": "wizard", "hp": 105.0},
		# Flanking Dungeon Labyrinth Wings
		{"x": -14.0, "z": -80.5, "name": "West Crypt Skeleton", "style": "skeleton", "hp": 110.0},
		{"x": -18.5, "z": -94.5, "name": "West Crypt Necromancer", "style": "necromancer", "hp": 110.0},
		{"x": 14.0, "z": -80.5, "name": "East Torture Berserker", "style": "berserker", "hp": 120.0},
		{"x": 18.5, "z": -94.5, "name": "East Torture Knight", "style": "knight", "hp": 120.0},
		# West Catacombs & Siege Wing + 2nd-Floor Terrace
		{"x": -33.5, "z": -72.5, "name": "Catacombs Skeleton", "style": "skeleton", "hp": 115.0},
		{"x": -27.0, "z": -80.0, "name": "Catacombs Necromancer", "style": "necromancer", "hp": 110.0},
		{"x": -33.0, "z": -88.5, "name": "Catacombs Berserker", "style": "berserker", "hp": 125.0},
		{"x": -33.0, "z": -98.0, "name": "Siege Juggernaut", "style": "juggernaut", "hp": 190.0},
		{"x": -30.0, "z": -88.0, "y": 16.55, "name": "Siege Terrace Knight", "style": "knight", "hp": 120.0},
		# Throne Room 1st-Floor Guards
		{"x": -6.5, "z": -104.0, "name": "Throne Guard Knight", "style": "knight", "hp": 125.0},
		{"x": 6.5, "z": -104.0, "name": "Throne Guard Berserker", "style": "berserker", "hp": 130.0},
	]
	for rc: Dictionary in road_coords:
		var e := ENEMY_SCENE.instantiate()
		e.enemy_name = rc["name"]
		e.enemy_style = rc["style"]
		e.max_hp = float(rc.get("hp", 95.0))
		if e.enemy_style == "juggernaut":
			e.attack_damage = 24.0
		elif e.enemy_style == "berserker":
			e.attack_damage = 19.0
		var y := float(rc["y"]) if rc.has("y") else (world_gen.get_height_at(rc["x"], rc["z"]) + 0.2 if world_gen else 0.2)
		e.position = Vector3(rc["x"], y, rc["z"])
		e.died.connect(_on_enemy_died)
		add_child(e)

	# High Castle Boss: Dread Lord Malakor (2nd Floor Boss Sanctum)
	var boss := ENEMY_SCENE.instantiate()
	boss.enemy_name = "Dread Lord Malakor"
	boss.enemy_style = "knight"
	boss.is_boss = true
	boss.is_final_boss = true
	boss.max_hp = 850.0
	boss.attack_damage = 34.0
	boss.attack_range = 3.2
	boss.attack_cooldown = 1.25
	boss.chase_speed = 5.4
	boss.detect_range = 24.0
	boss.gold_reward = 500
	boss.patrol_radius = 2.0
	boss.position = _boss_spawn
	boss.died.connect(_on_enemy_died)
	add_child(boss)


func _spawn_village_npcs_and_relics() -> void:
	# Friendly Goblin NPCs & Merchant in The Village Safe Hub (centered around z=150)
	_spawn_npc("merchant", "", "Quartermaster Grizzle", -6.5, 152.0, _on_merchant_interacted)
	_spawn_npc("npc", "alchemist", "Alchemist Vex", 5.5, 150.0, _on_npc_interacted)
	_spawn_npc("npc", "captain", "Captain Griznak", -5.0, 144.0, _on_npc_interacted)
	_spawn_npc("npc", "scout", "Scout Krik", 6.0, 156.0, _on_npc_interacted)

	# 5 Arcane Moonstones scattered across Camps, Mini-Castles, Shrine & Crypt
	var relic_xz := [
		Vector2(96.0, 38.0), Vector2(92.0, 128.0), Vector2(-88.0, 82.0),
		Vector2(-92.0, -24.0), Vector2(62.0, -128.0)
	]
	for p: Vector2 in relic_xz:
		var r := InteractableObject.new()
		r.kind = "relic"
		r.position = Vector3(p.x, world_gen.get_height_at(p.x, p.y) + 0.1, p.y)
		r.interacted.connect(_on_relic_collected)
		add_child(r)

	# 6 Extra Quest Chests (placed clear of gates and doorways)
	var chest_xz := [
		Vector2(105.0, -68.0), Vector2(-95.0, 145.0), Vector2(72.0, -14.0),
		Vector2(-120.0, 18.0), Vector2(-115.0, -110.0), Vector2(-5.5, -88.0)
	]
	for p: Vector2 in chest_xz:
		var c := InteractableObject.new()
		c.kind = "chest"
		c.position = Vector3(p.x, world_gen.get_height_at(p.x, p.y) + 0.05, p.y)
		c.interacted.connect(_on_chest_opened)
		add_child(c)


func _spawn_npc(k: String, id: String, n_name: String, x: float, z: float, cb: Callable) -> void:
	var n := InteractableObject.new()
	n.kind = k
	n.npc_id = id
	n.npc_name = n_name
	n.position = Vector3(x, world_gen.get_height_at(x, z) + 0.05 if world_gen else 0.05, z)
	n.interacted.connect(cb)
	add_child(n)
	if id != "":
		_quest_npcs[id] = n
		_refresh_npc_quest_marks()


func _on_enemy_died(enemy: Node3D, _is_boss: bool, is_final: bool, _drop_pos: Vector3) -> void:
	var spawn_p: Vector3 = enemy.get("_spawn_pos") if enemy.get("_spawn_pos") is Vector3 else enemy.global_position
	var ek := _entity_key(str(enemy.get("enemy_name")), spawn_p)
	if not _slain_keys.has(ek):
		_slain_keys.append(ek)
	var gold_amt: int = enemy.get("gold_reward")
	var estyle := str(enemy.get("enemy_style"))
	if is_final:
		_boss_killed = true
		player.add_reward(gold_amt, 50.0, false)
		player.add_xp(250)
		save_game()
		if hud and hud.has_method("show_victory"):
			hud.show_victory(player.gold, _play_time, _guards_killed)
	else:
		_guards_killed += 1
		player.add_reward(gold_amt, 10.0, false)
		var xp_gain := 32 if estyle == "juggernaut" else (22 if (estyle == "berserker" or estyle == "necromancer") else 18)
		player.add_xp(xp_gain)
		if _quest_ramparts_accepted and not _quest_ramparts_done and _guards_killed >= 8:
			_quest_ramparts_done = true
			player.max_hp += 35.0
			player.add_reward(80, 35.0, false)
			player.add_xp(110)
		save_game()
	_update_quest_text()


func _on_merchant_interacted(_obj: InteractableObject, _p: Node) -> void:
	if hud and hud.has_method("open_shop"):
		hud.open_shop()


func _on_relic_collected(obj: InteractableObject, _p: Node) -> void:
	var rk := _entity_key("relic", obj.global_position)
	if not _opened_keys.has(rk):
		_opened_keys.append(rk)
	_relics_collected += 1
	player.add_reward(20, 0.0, false)
	player.add_xp(20)
	if _relics_collected >= 5 and not _quest_relics_done:
		_quest_relics_done = true
		player.bonus_damage += 12.0
		player.add_reward(100, 30.0, false)
		player.add_xp(120)
	save_game()
	_update_quest_text()


func _on_chest_opened(obj: InteractableObject, _p: Node) -> void:
	var ck := _entity_key("chest", obj.global_position)
	if not _opened_keys.has(ck):
		_opened_keys.append(ck)
	_chests_opened += 1
	player.add_xp(15)
	if _quest_plunder_accepted and not _quest_plunder_done and _chests_opened >= 4:
		_quest_plunder_done = true
		player.max_stamina += 40.0
		player.add_reward(100, 20.0, false)
		player.add_xp(100)
	save_game()
	_update_quest_text()


func _setup_ambient_audio() -> void:
	if not sfx:
		return
	var wind_stream := sfx.get_stream("ambient_wind")
	if wind_stream:
		_ambient_wind = AudioStreamPlayer.new()
		_ambient_wind.stream = wind_stream
		_ambient_wind.volume_db = -18.0
		_ambient_wind.autoplay = true
		add_child(_ambient_wind)
	var river_stream := sfx.get_stream("ambient_river")
	if river_stream:
		_ambient_river = AudioStreamPlayer.new()
		_ambient_river.stream = river_stream
		_ambient_river.volume_db = -60.0
		_ambient_river.autoplay = true
		add_child(_ambient_river)


# Handle dialogue and quest progression when talking to Village NPCs
func _on_npc_interacted(obj: InteractableObject, _p: Node) -> void:
	if not hud or not hud.has_method("show_dialogue"):
		return
	match obj.npc_id:
		"alchemist":
			if _quest_relics_done:
				hud.show_dialogue("Alchemist Vex", "All 5 Arcane Moonstones recovered! +12 Damage & 100 Gold!")
			elif _quest_relics_accepted:
				hud.show_dialogue("Alchemist Vex", "Find 5 glowing Moonstones in the East Camp and High Castle (%d / 5)." % _relics_collected)
			else:
				_quest_relics_accepted = true
				_update_quest_text()
				hud.show_dialogue("Alchemist Vex", "Gather 5 Arcane Moonstones from the East Goblin Camp and High Castle for +12 Damage & 100 Gold!")
		"captain":
			if _quest_ramparts_done:
				hud.show_dialogue("Captain Griznak", "Eight enemies slain! Take +35 Max HP and storm the High Castle!")
			elif _quest_ramparts_accepted:
				hud.show_dialogue("Captain Griznak", "Slay 8 Knights or Warlocks in the East Camp or Castle Road (%d / 8)." % _guards_killed)
			else:
				_quest_ramparts_accepted = true
				_update_quest_text()
				hud.show_dialogue("Captain Griznak", "Head East to the Camp or North up the Castle Ramp! Slay 8 enemies for +35 Max HP & 80 Gold!")
		"scout":
			if _quest_plunder_done:
				hud.show_dialogue("Scout Krik", "Four chests plundered! +40 Max Stamina & 100 Gold!")
			elif _quest_plunder_accepted:
				hud.show_dialogue("Scout Krik", "Open 4 Treasure Chests in the East Camp or High Castle (%d / 4)." % _chests_opened)
			else:
				_quest_plunder_accepted = true
				_update_quest_text()
				hud.show_dialogue("Scout Krik", "Open 4 Treasure Chests in the East Camp or High Castle for +40 Max Stamina & 100 Gold!")


func _update_quest_text() -> void:
	if not hud or not hud.has_method("set_quest_text"):
		return
	var text := "MAIN: Storm the High Castle\n"
	text += "[%s] Slay Dread Lord Malakor" % ("X" if _boss_killed else " ")
	if _quest_relics_accepted:
		text += "\nSIDE: Moonstones (%d/5)%s" % [_relics_collected, " [DONE]" if _quest_relics_done else ""]
	if _quest_ramparts_accepted:
		text += "\nSIDE: Slay Enemies (%d/8)%s" % [mini(_guards_killed, 8), " [DONE]" if _quest_ramparts_done else ""]
	if _quest_plunder_accepted:
		text += "\nSIDE: Plunder Chests (%d/4)%s" % [mini(_chests_opened, 4), " [DONE]" if _quest_plunder_done else ""]
	hud.set_quest_text(text)
	_refresh_npc_quest_marks()


# Refresh overhead "!" / "?" quest markers on all registered Village NPCs
func _refresh_npc_quest_marks() -> void:
	var states := {
		"alchemist": "none" if _quest_relics_done else ("active" if _quest_relics_accepted else "pending"),
		"captain": "none" if _quest_ramparts_done else ("active" if _quest_ramparts_accepted else "pending"),
		"scout": "none" if _quest_plunder_done else ("active" if _quest_plunder_accepted else "pending"),
	}
	for id: String in states.keys():
		if _quest_npcs.has(id) and is_instance_valid(_quest_npcs[id]):
			var npc: Node = _quest_npcs[id]
			if npc.has_method("set_quest_mark"):
				npc.set_quest_mark(states[id])
