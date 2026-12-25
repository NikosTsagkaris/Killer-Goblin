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
var sfx: SfxManager

var _player_spawn := Vector3(0, 0.3, 25)
var _boss_spawn := Vector3(0, 12.2, -83)
var _camp_spawns: Array[Vector3] = []

var _guards_killed: int = 0
var _boss_killed: bool = false
var _play_time: float = 0.0

var _quest_relics_accepted: bool = false
var _relics_collected: int = 0
var _quest_relics_done: bool = false
var _quest_ramparts_accepted: bool = false
var _quest_ramparts_done: bool = false
var _quest_plunder_accepted: bool = false
var _chests_opened: int = 0
var _quest_plunder_done: bool = false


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


func _process(delta: float) -> void:
	if player.gameplay_active and not _boss_killed:
		_play_time += delta


func start_new_game(diff: String = "normal") -> void:
	difficulty = diff
	player.difficulty = diff
	if world_gen and world_gen.has_method("ensure_zone_loaded"):
		world_gen.ensure_zone_loaded("GrandCitadel")
	_spawn_enemies()
	_apply_difficulty_to_existing_enemies()
	player.gameplay_active = true
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func continue_saved_game(diff: String = "normal") -> void:
	difficulty = diff
	player.difficulty = diff
	if world_gen and world_gen.has_method("ensure_zone_loaded"):
		world_gen.ensure_zone_loaded("GrandCitadel")
	_spawn_enemies()
	_apply_difficulty_to_existing_enemies()
	_load_save()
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


func has_save_file() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


func save_game() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({
			"gold": player.gold,
			"bonus_damage": player.bonus_damage,
			"max_hp": player.max_hp,
			"max_stamina": player.max_stamina,
			"stamina_regen": player.stamina_regen,
		}))
		f.close()


func _load_save() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if not f:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		var d := parsed as Dictionary
		player.gold = int(d.get("gold", 0))
		player.bonus_damage = float(d.get("bonus_damage", 0.0))
		player.max_hp = float(d.get("max_hp", 100.0))
		player.hp = player.max_hp
		player.max_stamina = float(d.get("max_stamina", 100.0))
		player.stamina = player.max_stamina
		player.stamina_regen = float(d.get("stamina_regen", 18.0))
		player._emit_stats()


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


func _spawn_enemies() -> void:
	# Spawn Knights & Dark Wizards at the East Camp markers
	for i: int in range(_camp_spawns.size()):
		var e := ENEMY_SCENE.instantiate()
		var is_mage := (i % 3 == 1)
		e.enemy_name = "Camp Warlock" if is_mage else "Camp Knight"
		e.enemy_style = "wizard" if is_mage else "knight"
		e.max_hp = 70.0 if is_mage else 85.0
		e.position = _camp_spawns[i]
		e.died.connect(_on_enemy_died)
		add_child(e)

	# Castle Road, Courtyard & Dungeon Guards (Knights & Wizards only)
	var road_coords := [
		{"x": -3.0, "z": -18.0, "name": "Road Knight", "style": "knight"},
		{"x": 3.0, "z": -34.0, "name": "Road Sorcerer", "style": "wizard"},
		{"x": -7.5, "z": -56.0, "name": "Courtyard Knight", "style": "knight"},
		{"x": 7.5, "z": -56.0, "name": "Courtyard Warlock", "style": "wizard"},
		{"x": -6.0, "z": -70.0, "name": "Gatehouse Knight", "style": "knight"},
		{"x": 6.0, "z": -70.0, "name": "Gatehouse Battle Mage", "style": "wizard"},
		{"x": -21.5, "z": -58.0, "y": 16.55, "name": "West Rampart Archer", "style": "wizard"},
		{"x": 21.5, "z": -58.0, "y": 16.55, "name": "East Rampart Knight", "style": "knight"},
		{"x": -14.0, "z": -78.0, "y": 16.55, "name": "Inner Wall Warden", "style": "knight"},
		{"x": -3.2, "z": -84.0, "name": "Dungeon Knight", "style": "knight"},
		{"x": 3.2, "z": -88.0, "name": "Dungeon Sorcerer", "style": "wizard"},
		{"x": 0.0, "z": -94.0, "name": "Dungeon Warden", "style": "knight"},
	]
	for rc: Dictionary in road_coords:
		var e := ENEMY_SCENE.instantiate()
		e.enemy_name = rc["name"]
		e.enemy_style = rc["style"]
		e.max_hp = 95.0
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
	# Friendly Goblin NPCs & Merchant in The Village Safe Hub (centered around z=52)
	_spawn_npc("merchant", "", "Quartermaster Grizzle", -6.5, 54.0, _on_merchant_interacted)
	_spawn_npc("npc", "alchemist", "Alchemist Vex", 5.5, 52.0, _on_npc_interacted)
	_spawn_npc("npc", "captain", "Captain Griznak", -5.0, 46.0, _on_npc_interacted)
	_spawn_npc("npc", "scout", "Scout Krik", 6.0, 58.0, _on_npc_interacted)

	# 5 Arcane Moonstones scattered across Camps, Mini-Castles & Crypt
	var relic_xz := [
		Vector2(58.0, 20.0), Vector2(52.0, 58.0), Vector2(-58.0, 28.0),
		Vector2(-54.0, -22.0), Vector2(-24.0, -40.0)
	]
	for p: Vector2 in relic_xz:
		var r := InteractableObject.new()
		r.kind = "relic"
		r.position = Vector3(p.x, world_gen.get_height_at(p.x, p.y) + 0.1, p.y)
		r.interacted.connect(_on_relic_collected)
		add_child(r)

	# 6 Extra Quest Chests (placed clear of gates and doorways)
	var chest_xz := [
		Vector2(56.0, -32.0), Vector2(-52.0, 62.0), Vector2(30.0, -10.0),
		Vector2(-12.0, -68.0), Vector2(12.0, -68.0), Vector2(-5.5, -88.0)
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


func _on_enemy_died(enemy: Node3D, _is_boss: bool, is_final: bool, _drop_pos: Vector3) -> void:
	var gold_amt: int = enemy.get("gold_reward")
	if is_final:
		_boss_killed = true
		player.add_reward(gold_amt, 50.0, false)
		save_game()
		if hud and hud.has_method("show_victory"):
			hud.show_victory(player.gold, _play_time, _guards_killed)
	else:
		_guards_killed += 1
		player.add_reward(gold_amt, 10.0, false)
		if _quest_ramparts_accepted and not _quest_ramparts_done and _guards_killed >= 8:
			_quest_ramparts_done = true
			player.max_hp += 35.0
			player.add_reward(80, 35.0, false)
	_update_quest_text()


func _on_merchant_interacted(_obj: InteractableObject, _p: Node) -> void:
	if hud and hud.has_method("open_shop"):
		hud.open_shop()


func _on_relic_collected(_obj: InteractableObject, _p: Node) -> void:
	_relics_collected += 1
	player.add_reward(20, 0.0, false)
	if _relics_collected >= 5 and not _quest_relics_done:
		_quest_relics_done = true
		player.bonus_damage += 12.0
		player.add_reward(100, 30.0, false)
	_update_quest_text()


func _on_chest_opened(_obj: InteractableObject, _p: Node) -> void:
	_chests_opened += 1
	if _quest_plunder_accepted and not _quest_plunder_done and _chests_opened >= 4:
		_quest_plunder_done = true
		player.max_stamina += 40.0
		player.add_reward(100, 20.0, false)
	_update_quest_text()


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
