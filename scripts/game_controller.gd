extends Node3D

## Coordinates music looping, SFX, 3-stage castle progression, traps,
## ranged archers, bosses, Save/Load, Settings, and HUD.

const ENEMY_SCENE := preload("res://scenes/enemy.tscn")
const SAVE_PATH := "user://savegame.json"
const SETTINGS_PATH := "user://settings.json"

@onready var player: CharacterBody3D = $Player
@onready var music_player: AudioStreamPlayer = $MusicPlayer
@onready var hud: CanvasLayer = $HUD

var difficulty: String = "normal" # "easy", "normal", "hard"
var sfx: SfxManager
var _guards_killed: int = 0
var _boss_killed: bool = false
var _dungeon_entered: bool = false
var _jailer_killed: bool = false
var _throne_entered: bool = false
var _final_boss_killed: bool = false
var _play_time: float = 0.0

var _quest_relics_accepted: bool = false
var _relics_collected: int = 0
var _quest_relics_done: bool = false
var _quest_ramparts_accepted: bool = false
var _quest_ramparts_done: bool = false
var _quest_crypt_accepted: bool = false
var _skulls_collected: int = 0
var _crypt_boss_killed: bool = false
var _quest_crypt_done: bool = false
var _quest_strongholds_accepted: bool = false
var _stronghold_bosses_killed: int = 0
var _quest_strongholds_done: bool = false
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

	_spawn_interactables()
	_load_settings()

	if hud and hud.has_method("bind_game"):
		hud.bind_game(self, player, music_player)
	_update_quest_text()


func _process(delta: float) -> void:
	if player.gameplay_active and not _final_boss_killed:
		_play_time += delta


func start_new_game(diff: String = "normal") -> void:
	difficulty = diff
	player.difficulty = diff
	_spawn_enemies()
	_spawn_traps()
	_apply_difficulty_to_existing_enemies()
	player.gameplay_active = true
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func continue_saved_game(diff: String = "normal") -> void:
	difficulty = diff
	player.difficulty = diff
	_spawn_enemies()
	_spawn_traps()
	_apply_difficulty_to_existing_enemies()
	_load_save()
	player.gameplay_active = true
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _apply_difficulty_to_existing_enemies() -> void:
	var hp_mult := 1.0
	var dmg_mult := 1.0
	var gold_mult := 1.0
	if difficulty == "easy":
		hp_mult = 0.7
		dmg_mult = 0.65
	elif difficulty == "hard":
		hp_mult = 1.45
		dmg_mult = 1.5
		gold_mult = 1.5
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
	var data := {
		"gold": player.gold,
		"bonus_damage": player.bonus_damage,
		"max_hp": player.max_hp,
		"max_stamina": player.max_stamina,
		"stamina_regen": player.stamina_regen,
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data))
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


func save_settings(music_vol: float, sfx_vol: float, sens: float, fullscreen: bool, font_sz: int = 16, muted: bool = false) -> void:
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({
			"music_vol": music_vol,
			"sfx_vol": sfx_vol,
			"sens": sens,
			"fullscreen": fullscreen,
			"font_sz": font_sz,
			"muted": muted
		}))
		f.close()
	_apply_settings(music_vol, sfx_vol, sens, fullscreen, muted)


func _load_settings() -> void:
	if not FileAccess.file_exists(SETTINGS_PATH):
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
			bool(d.get("muted", false))
		)


func _apply_settings(music_vol: float, sfx_vol: float, sens: float, fullscreen: bool, muted: bool = false) -> void:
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


func _spawn_enemies() -> void:
	# Courtyard, Barracks, Armory, Road, Village, Supply Depot, Crypt & Outposts (24 Soldiers!)
	var courtyard_spawns := [
		{"pos": Vector3(-14.0, 0.15, 14.0), "name": "Castle Knight", "ranged": false},
		{"pos": Vector3(14.0, 0.15, 12.0), "name": "Castle Sentinel", "ranged": false},
		{"pos": Vector3(-25.0, 0.40, 14.0), "name": "Barracks Knight", "ranged": false},
		{"pos": Vector3(25.0, 0.40, 14.0), "name": "Armory Guard", "ranged": false},
		{"pos": Vector3(-16.0, 0.15, -6.0), "name": "Castle Crossbowman", "ranged": true},
		{"pos": Vector3(16.0, 0.15, -6.0), "name": "Castle Crossbowman", "ranged": true},
		{"pos": Vector3(-3.0, 0.15, 58.0), "name": "Road Vanguard", "ranged": false},
		{"pos": Vector3(3.5, 0.15, 76.0), "name": "Road Crossbowman", "ranged": true},
		{"pos": Vector3(-52.0, 0.15, 92.0), "name": "Village Guard", "ranged": false},
		{"pos": Vector3(-60.0, 0.15, 90.0), "name": "Village Crossbowman", "ranged": true},
		{"pos": Vector3(-50.0, 0.15, 100.0), "name": "Village Sentinel", "ranged": false},
		{"pos": Vector3(54.0, 0.15, 94.0), "name": "Depot Knight", "ranged": false},
		{"pos": Vector3(62.0, 0.15, 94.0), "name": "Depot Crossbowman", "ranged": true},
		{"pos": Vector3(76.0, 0.15, 55.0), "name": "Watchtower Knight", "ranged": false},
		{"pos": Vector3(-76.0, 0.15, 58.0), "name": "Shrine Sentinel", "ranged": false},
		{"pos": Vector3(-65.0, 0.15, -12.0), "name": "Crypt Guard", "ranged": false},
		{"pos": Vector3(-71.0, 0.15, -12.0), "name": "Crypt Crossbowman", "ranged": true},
		{"pos": Vector3(98.0, 0.15, 138.0), "name": "Outpost Knight", "ranged": false},
		{"pos": Vector3(-98.0, 0.15, 140.0), "name": "Outpost Crossbowman", "ranged": true},
	]
	for s: Dictionary in courtyard_spawns:
		var e := ENEMY_SCENE.instantiate()
		e.enemy_name = s["name"]
		e.enemy_style = "knight"
		e.is_ranged = s["ranged"]
		if s["ranged"]:
			e.detect_range = 16.0
			e.attack_range = 12.0
			e.attack_cooldown = 1.9
			e.max_hp = 65.0
		else:
			e.max_hp = 85.0
		e.position = s["pos"]
		e.died.connect(_on_enemy_died)
		add_child(e)

	# 3 Regional Mini-Bosses (Village Bailiff, Fort Commander, Crypt Champion)
	var mini_bosses := [
		{"pos": Vector3(-56.0, 0.15, 96.0), "name": "Village Bailiff", "hp": 190.0},
		{"pos": Vector3(82.0, 0.15, 62.0), "name": "Fort Commander", "hp": 210.0},
		{"pos": Vector3(-68.0, 0.35, -18.0), "name": "Crypt Champion", "hp": 230.0},
	]
	for mb: Dictionary in mini_bosses:
		var b := ENEMY_SCENE.instantiate()
		b.enemy_name = mb["name"]
		b.enemy_style = "knight"
		b.is_boss = true
		b.max_hp = mb["hp"]
		b.attack_damage = 20.0
		b.gold_reward = 90
		b.patrol_radius = 4.0
		b.position = mb["pos"]
		b.died.connect(_on_enemy_died)
		add_child(b)

	# Keep Warden Boss on Terrace (z = -20.5)
	var boss := ENEMY_SCENE.instantiate()
	boss.enemy_name = "Keep Warden"
	boss.enemy_style = "knight"
	boss.is_boss = true
	boss.max_hp = 200.0
	boss.attack_damage = 22.0
	boss.gold_reward = 100
	boss.patrol_radius = 3.0
	boss.position = Vector3(0, 2.35, -20.5)
	boss.died.connect(_on_enemy_died)
	add_child(boss)

	# Underkeep Dungeon Enemies (y = 2.2, z = -26..-70)
	var dungeon_spawns := [
		{"pos": Vector3(-5.5, 2.35, -36.0), "name": "Dungeon Knight", "ranged": false},
		{"pos": Vector3(5.5, 2.35, -52.0), "name": "Dungeon Crossbowman", "ranged": true},
	]
	for s: Dictionary in dungeon_spawns:
		var e := ENEMY_SCENE.instantiate()
		e.enemy_name = s["name"]
		e.enemy_style = "knight"
		e.is_ranged = s["ranged"]
		e.max_hp = 95.0
		if s["ranged"]:
			e.detect_range = 16.0
			e.attack_range = 12.0
		e.position = s["pos"]
		e.died.connect(_on_enemy_died)
		add_child(e)

	# Dungeon Jailer Mini-Boss (z = -66)
	var jailer := ENEMY_SCENE.instantiate()
	jailer.enemy_name = "Dungeon Jailer"
	jailer.enemy_style = "knight"
	jailer.is_boss = true
	jailer.max_hp = 260.0
	jailer.attack_damage = 25.0
	jailer.gold_reward = 140
	jailer.patrol_radius = 2.5
	jailer.position = Vector3(0, 2.35, -66.0)
	jailer.died.connect(_on_enemy_died)
	add_child(jailer)

	# Final Boss inside Throne Room (y = 2.2, z = -74..-118)
	var final_boss := ENEMY_SCENE.instantiate()
	final_boss.enemy_name = "Dread Lord Malakor"
	final_boss.enemy_style = "knight"
	final_boss.is_boss = true
	final_boss.is_final_boss = true
	final_boss.max_hp = 420.0
	final_boss.attack_damage = 28.0
	final_boss.chase_speed = 5.0
	final_boss.detect_range = 16.0
	final_boss.gold_reward = 250
	final_boss.patrol_radius = 2.0
	final_boss.position = Vector3(0, 2.35, -108.0)
	final_boss.died.connect(_on_enemy_died)
	add_child(final_boss)


func _spawn_traps() -> void:
	var trap_positions: Array[Vector3] = [
		Vector3(-2.5, 2.22, -33.0),
		Vector3(2.5, 2.22, -33.0),
		Vector3(0.0, 2.22, -46.0),
		Vector3(0.0, 2.22, -58.0),
	]
	for i: int in range(trap_positions.size()):
		var t := SpikeTrap.new()
		t.phase_offset = i * 0.9
		t.position = trap_positions[i]
		add_child(t)


func _spawn_interactables() -> void:
	var chest_positions: Array[Vector3] = [
		Vector3(-30.0, 0.05, 26.0),
		Vector3(30.0, 0.05, 26.0),
		Vector3(30.0, 0.05, -24.0),
		Vector3(-25.0, 0.35, 6.0),
		Vector3(25.0, 0.35, 6.0),
		Vector3(-10.5, 2.2, -48.0),
		Vector3(10.5, 2.2, -48.0),
		Vector3(-12.0, 2.2, -106.0),
		Vector3(12.0, 2.2, -106.0),
		Vector3(-15.5, 0.05, 112.0),
		Vector3(-56.0, 0.35, 86.0),
		Vector3(58.0, 0.35, 90.0),
		Vector3(80.0, 0.05, 60.0),
		Vector3(-82.0, 0.65, 54.0),
		Vector3(104.0, 0.05, 136.0),
		Vector3(-104.0, 0.05, 138.0),
	]
	for pos: Vector3 in chest_positions:
		var chest := InteractableObject.new()
		chest.kind = "chest"
		chest.position = pos
		chest.interacted.connect(_on_chest_opened)
		add_child(chest)

	# Courtyard -> Underkeep (Swinging Gates at z = -24.5)
	var keep_door := InteractableObject.new()
	keep_door.kind = "keep_door"
	keep_door.position = Vector3(0, 2.2, -24.5)
	keep_door.interacted.connect(_on_enter_dungeon)
	add_child(keep_door)

	# Underkeep -> Throne Room (Swinging Gates at z = -72.5)
	var dungeon_door := InteractableObject.new()
	dungeon_door.kind = "dungeon_door"
	dungeon_door.position = Vector3(0, 2.2, -72.5)
	dungeon_door.interacted.connect(_on_enter_throne_room)
	add_child(dungeon_door)

	# Goblin Merchant & Quest-Giving NPCs at the Siege Camp OUTSIDE the Castle
	var merchant := InteractableObject.new()
	merchant.kind = "merchant"
	merchant.position = Vector3(-8.5, 0.05, 112.5)
	merchant.interacted.connect(_on_merchant_interacted)
	add_child(merchant)

	var alchemist := InteractableObject.new()
	alchemist.kind = "npc"
	alchemist.npc_id = "alchemist"
	alchemist.npc_name = "Alchemist Vex"
	alchemist.position = Vector3(4.5, 0.05, 111.0)
	alchemist.interacted.connect(_on_npc_interacted)
	add_child(alchemist)

	var captain := InteractableObject.new()
	captain.kind = "npc"
	captain.npc_id = "captain"
	captain.npc_name = "Captain Griznak"
	captain.position = Vector3(-4.5, 0.05, 111.0)
	captain.interacted.connect(_on_npc_interacted)
	add_child(captain)

	var scholar := InteractableObject.new()
	scholar.kind = "npc"
	scholar.npc_id = "scholar"
	scholar.npc_name = "Scholar Zik"
	scholar.position = Vector3(6.0, 0.05, 116.5)
	scholar.interacted.connect(_on_npc_interacted)
	add_child(scholar)

	var warchief := InteractableObject.new()
	warchief.kind = "npc"
	warchief.npc_id = "warchief"
	warchief.npc_name = "Warchief Brog"
	warchief.position = Vector3(-11.0, 0.05, 115.5)
	warchief.interacted.connect(_on_npc_interacted)
	add_child(warchief)

	var scout := InteractableObject.new()
	scout.kind = "npc"
	scout.npc_id = "scout"
	scout.npc_name = "Scout Krik"
	scout.position = Vector3(11.0, 0.05, 114.5)
	scout.interacted.connect(_on_npc_interacted)
	add_child(scout)

	# 5 Arcane Moonstone Relics across the Realm
	var relic_positions: Array[Vector3] = [
		Vector3(78.0, 0.1, 58.0),
		Vector3(-78.0, 0.65, 58.0),
		Vector3(-100.0, 0.1, 140.0),
		Vector3(-66.0, 0.35, 96.0),
		Vector3(68.0, 0.35, 98.0),
	]
	for pos: Vector3 in relic_positions:
		var r := InteractableObject.new()
		r.kind = "relic"
		r.position = pos
		r.interacted.connect(_on_relic_collected)
		add_child(r)

	# 3 Cursed Skulls in the Northern Crypt
	for sp: Vector3 in [Vector3(-64.0, 0.1, -24.0), Vector3(-72.0, 0.1, -24.0), Vector3(-68.0, 0.35, -18.0)]:
		var sk := InteractableObject.new()
		sk.kind = "skull"
		sk.position = sp
		sk.interacted.connect(_on_skull_collected)
		add_child(sk)


func _on_enemy_died(enemy: Node3D, is_boss: bool, is_final: bool, _drop_pos: Vector3) -> void:
	var gold_amt: int = enemy.get("gold_reward")
	if is_final:
		_final_boss_killed = true
		player.add_reward(gold_amt, 50.0, false)
		save_game()
		if hud and hud.has_method("show_victory"):
			hud.show_victory(player.gold, _play_time, _guards_killed)
	elif is_boss and enemy.enemy_name == "Dungeon Jailer":
		_jailer_killed = true
		player.has_throne_key = true
		player.add_reward(gold_amt, 35.0, false)
		save_game()
	elif is_boss and enemy.enemy_name == "Keep Warden":
		_boss_killed = true
		player.add_reward(gold_amt, 25.0, true)
		save_game()
	elif is_boss:
		if enemy.enemy_name == "Crypt Champion":
			_crypt_boss_killed = true
			_check_crypt_quest()
		else:
			_stronghold_bosses_killed += 1
			if _quest_strongholds_accepted and not _quest_strongholds_done and _stronghold_bosses_killed >= 2:
				_quest_strongholds_done = true
				player.max_hp += 40.0
				player.add_reward(150, 40.0, false)
		player.add_reward(gold_amt, 25.0, false)
		save_game()
	else:
		_guards_killed += 1
		player.add_reward(gold_amt, 10.0, false)
		if _quest_ramparts_accepted and not _quest_ramparts_done and _guards_killed >= 10:
			_quest_ramparts_done = true
			player.max_hp += 35.0
			player.add_reward(80, 35.0, false)
	_update_quest_text()


func _on_enter_dungeon(_obj: InteractableObject, _p: Node) -> void:
	_dungeon_entered = true
	_update_quest_text()


func _on_enter_throne_room(_obj: InteractableObject, _p: Node) -> void:
	_throne_entered = true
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


func _on_skull_collected(_obj: InteractableObject, _p: Node) -> void:
	_skulls_collected += 1
	player.add_reward(25, 0.0, false)
	_check_crypt_quest()
	_update_quest_text()


func _check_crypt_quest() -> void:
	if _quest_crypt_accepted and not _quest_crypt_done and _crypt_boss_killed and _skulls_collected >= 3:
		_quest_crypt_done = true
		player.bonus_damage += 15.0
		player.add_reward(120, 35.0, false)


func _on_chest_opened(_obj: InteractableObject, _p: Node) -> void:
	_chests_opened += 1
	if _quest_plunder_accepted and not _quest_plunder_done and _chests_opened >= 6:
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
				hud.show_dialogue("Alchemist Vex", "Magnificent! Those 5 Arcane Moonstones surged your blade with +12 Damage and 100 Gold!")
			elif _quest_relics_accepted:
				hud.show_dialogue("Alchemist Vex", "Find all 5 glowing blue Moonstones in the Watchtower, Shrine, Outpost, Village & Depot (%d / 5)." % _relics_collected)
			else:
				_quest_relics_accepted = true
				_update_quest_text()
				hud.show_dialogue("Alchemist Vex", "Five Arcane Moonstones fell across the valley. Bring them to me for +12 Attack Power & 100 Gold!")
		"captain":
			if _quest_ramparts_done:
				hud.show_dialogue("Captain Griznak", "The enemy ranks are broken! Take that +35 Max HP and storm the Iron Keep!")
			elif _quest_ramparts_accepted:
				hud.show_dialogue("Captain Griznak", "Keep fighting! Slay 10 Human Soldiers across the road, village, and castle (%d / 10)." % _guards_killed)
			else:
				_quest_ramparts_accepted = true
				_update_quest_text()
				hud.show_dialogue("Captain Griznak", "The Knights hold the valley and castle. Slay 10 Soldiers for +35 Max HP & 80 Gold!")
		"scholar":
			if _quest_crypt_done:
				hud.show_dialogue("Scholar Zik", "The Northern Crypt is cleansed! +15 Damage and 120 Gold are yours.")
			elif _quest_crypt_accepted:
				hud.show_dialogue("Scholar Zik", "Head Northwest to the Northern Crypt (-68, -18). Slay the Crypt Champion and gather 3 Cursed Skulls (%d/3)." % _skulls_collected)
			else:
				_quest_crypt_accepted = true
				_update_quest_text()
				hud.show_dialogue("Scholar Zik", "Northwest of the castle lies the Northern Crypt. Slay its Crypt Champion and recover 3 Cursed Skulls for +15 Damage & 120 Gold!")
		"warchief":
			if _quest_strongholds_done:
				hud.show_dialogue("Warchief Brog", "Both outer commanders have fallen! +40 Max HP & 150 Gold!")
			elif _quest_strongholds_accepted:
				hud.show_dialogue("Warchief Brog", "Crush the Village Bailiff (West Village) and Fort Commander (East Fort) (%d / 2)." % _stronghold_bosses_killed)
			else:
				_quest_strongholds_accepted = true
				_update_quest_text()
				hud.show_dialogue("Warchief Brog", "Before storming the Keep, slay the Village Bailiff (West) and Fort Commander (East) for +40 Max HP & 150 Gold!")
		"scout":
			if _quest_plunder_done:
				hud.show_dialogue("Scout Krik", "Six chests plundered! +40 Max Stamina & 100 Gold!")
			elif _quest_plunder_accepted:
				hud.show_dialogue("Scout Krik", "Loot 6 Treasure Chests across the houses, towers, and castle (%d / 6)." % _chests_opened)
			else:
				_quest_plunder_accepted = true
				_update_quest_text()
				hud.show_dialogue("Scout Krik", "There are treasure chests in every village house, tower, and barracks. Loot 6 Chests for +40 Max Stamina & 100 Gold!")


func _update_quest_text() -> void:
	if not hud or not hud.has_method("set_quest_text"):
		return
	var text := "MAIN: Siege of the Keep\n"
	text += "[%s] Keep Warden  [%s] Underkeep\n" % ["X" if _boss_killed else " ", "X" if _dungeon_entered else " "]
	text += "[%s] Jailer  [%s] Throne  [%s] Malakor" % ["X" if _jailer_killed else " ", "X" if _throne_entered else " ", "X" if _final_boss_killed else " "]
	if _quest_relics_accepted:
		text += "\nSIDE: Moonstones (%d/5)%s" % [_relics_collected, " [DONE]" if _quest_relics_done else ""]
	if _quest_ramparts_accepted:
		text += "\nSIDE: Slay Soldiers (%d/10)%s" % [mini(_guards_killed, 10), " [DONE]" if _quest_ramparts_done else ""]
	if _quest_crypt_accepted:
		text += "\nSIDE: Crypt (%d/3 Skulls)%s" % [_skulls_collected, " [DONE]" if _quest_crypt_done else ""]
	if _quest_strongholds_accepted:
		text += "\nSIDE: Strongholds (%d/2)%s" % [mini(_stronghold_bosses_killed, 2), " [DONE]" if _quest_strongholds_done else ""]
	if _quest_plunder_accepted:
		text += "\nSIDE: Plunder Chests (%d/6)%s" % [mini(_chests_opened, 6), " [DONE]" if _quest_plunder_done else ""]
	hud.set_quest_text(text)
