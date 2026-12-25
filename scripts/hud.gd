extends CanvasLayer

## Project Zomboid-inspired UI:
## - Moody left-aligned Main Menu over live 3D Castle background + vignette
## - Difficulty Preset selector screen
## - Iconic black-screen narrative Loading Screen ("THIS IS HOW YOU CONQUERED")
## - Tabbed Options Menu (Display / Audio / Controls)
## - Full MMO Gameplay HUD, Target Frame, Skill Bar, Shop, Pause, Victory

const MINIMAP_SCRIPT := preload("res://scripts/minimap_hud.gd")

var _controller: Node
var _player: CharacterBody3D
var _music: AudioStreamPlayer

var _ui_theme: Theme
var _gameplay_root: Control
var _splash_root: ColorRect
var _home_root: Control
var _diff_root: Control
var _loading_root: ColorRect
var _options_root: Control

var _hp_bar: ProgressBar
var _hp_label: Label
var _stm_bar: ProgressBar
var _stm_label: Label
var _xp_bar: ProgressBar
var _xp_label: Label
var _loot_label: Label
var _quest_label: Label
var _prompt_label: Label
var _combo_label: Label
var _skill_labels: Array[Label] = []

var _target_panel: PanelContainer
var _target_name_lbl: Label
var _target_hp_bar: ProgressBar
var _target_enemy: Node3D = null
var _target_timer: float = 0.0

var _continue_btn: Button
var _diff_desc_lbl: Label
var _selected_diff: String = "normal"
var _diff_btns: Dictionary = {}
var _minimap: Control
var _selected_slot: int = 1
var _slot_panel: PanelContainer
var _slot_title_lbl: Label
var _slot_buttons: Array[Button] = []
var _slot_del_buttons: Array[Button] = []
var _pending_delete_slot: int = -1
var _slot_mode: String = "load" # "load", "new", "save", "save_menu", "save_quit"
var _loading_is_continue: bool = false
var _loading_ready: bool = false

var _pause_panel: PanelContainer
var _death_panel: PanelContainer
var _victory_panel: PanelContainer
var _shop_panel: PanelContainer
var _shop_btn_dmg: Button
var _shop_btn_armor: Button
var _shop_btn_stamina: Button
var _stats_panel: PanelContainer
var _stats_body_lbl: Label
var _dialogue_panel: PanelContainer
var _dialogue_speaker_lbl: Label
var _dialogue_body_lbl: Label
var _shop_gold_lbl: Label
var _victory_label: Label
var _mute_btn: Button
var _muted: bool = false

var _tab_display: Control
var _tab_audio: Control
var _tab_controls: Control
var _music_slider: HSlider
var _sfx_slider: HSlider
var _mute_check: CheckButton
var _font_select: OptionButton
var _gfx_select: OptionButton
var _sens_slider: HSlider
var _fs_check: CheckButton
var _options_return_to: String = "home"
var _rebinding_action: String = ""
var _rebinding_joy: String = ""
var _rebind_btns: Dictionary = {}
var _joy_rebind_btns: Dictionary = {}
var _pad_status_lbl: Label
const KEYBINDS_PATH := "user://keybinds.cfg"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_init_gamepad_and_keybinds()
	Input.joy_connection_changed.connect(func(_id: int, _conn: bool) -> void: _update_pad_status())
	_ui_theme = _create_dark_fantasy_theme()
	_build_ui()
	_run_splash_screen()


const ALL_REBIND_ACTIONS := [
	["move_forward", "Move Forward", KEY_W, -1],
	["move_backward", "Move Backward", KEY_S, -1],
	["move_left", "Move Left", KEY_A, -1],
	["move_right", "Move Right", KEY_D, -1],
	["jump", "Jump", KEY_SPACE, JOY_BUTTON_A],
	["sprint", "Sprint", KEY_SHIFT, JOY_BUTTON_LEFT_STICK],
	["toggle_run", "Toggle Run", KEY_R, JOY_BUTTON_DPAD_DOWN],
	["lock_on", "Lock-On Target", KEY_TAB, JOY_BUTTON_RIGHT_STICK],
	["skill_cleave", "Skill: Cleave", KEY_1, JOY_BUTTON_RIGHT_SHOULDER],
	["skill_whirlwind", "Skill: Whirlwind", KEY_2, JOY_BUTTON_LEFT_SHOULDER],
	["skill_heal", "Skill: Heal", KEY_3, JOY_BUTTON_Y],
	["dodge", "Dodge Roll", KEY_Q, JOY_BUTTON_B],
	["interact", "Interact", KEY_E, JOY_BUTTON_X],
	["open_shop", "Merchant Shop", KEY_B, JOY_BUTTON_DPAD_UP],
	["toggle_stats", "Player Stats", KEY_C, JOY_BUTTON_DPAD_LEFT],
	["toggle_map", "World Map", KEY_M, JOY_BUTTON_DPAD_RIGHT],
]

func _init_gamepad_and_keybinds() -> void:
	for entry: Array in ALL_REBIND_ACTIONS:
		var act: String = entry[0]
		if not InputMap.has_action(act):
			InputMap.add_action(act)
			var ke := InputEventKey.new()
			ke.physical_keycode = int(entry[2]) as Key
			InputMap.action_add_event(act, ke)
		var def_jb: int = int(entry[3])
		if def_jb >= 0:
			var jb := InputEventJoypadButton.new()
			jb.button_index = def_jb as JoyButton
			InputMap.action_add_event(act, jb)
	for jb_pair: Array in [["ui_accept", JOY_BUTTON_A], ["ui_cancel", JOY_BUTTON_B], ["ui_up", JOY_BUTTON_DPAD_UP], ["ui_down", JOY_BUTTON_DPAD_DOWN], ["ui_left", JOY_BUTTON_DPAD_LEFT], ["ui_right", JOY_BUTTON_DPAD_RIGHT]]:
		if InputMap.has_action(jb_pair[0]):
			var ui_jb := InputEventJoypadButton.new()
			ui_jb.button_index = jb_pair[1]
			InputMap.action_add_event(jb_pair[0], ui_jb)
	# Register standard gamepad left-stick on movement actions & UI navigation
	var joy_axes := {
		"move_forward": [JOY_AXIS_LEFT_Y, -1.0],
		"move_backward": [JOY_AXIS_LEFT_Y, 1.0],
		"move_left": [JOY_AXIS_LEFT_X, -1.0],
		"move_right": [JOY_AXIS_LEFT_X, 1.0],
		"ui_up": [JOY_AXIS_LEFT_Y, -1.0],
		"ui_down": [JOY_AXIS_LEFT_Y, 1.0],
		"ui_left": [JOY_AXIS_LEFT_X, -1.0],
		"ui_right": [JOY_AXIS_LEFT_X, 1.0],
	}
	for act: String in joy_axes.keys():
		if InputMap.has_action(act):
			var jm := InputEventJoypadMotion.new()
			jm.axis = joy_axes[act][0]
			jm.axis_value = joy_axes[act][1]
			InputMap.action_add_event(act, jm)
	# Load saved custom keyboard & controller bindings
	var cfg := ConfigFile.new()
	if cfg.load(KEYBINDS_PATH) == OK:
		for entry: Array in ALL_REBIND_ACTIONS:
			var act: String = entry[0]
			var kc := int(cfg.get_value("keys", act, 0))
			if kc > 0 and InputMap.has_action(act):
				_apply_keybind(act, kc, false)
			var jc := int(cfg.get_value("joy", act, -1))
			if jc >= 0 and InputMap.has_action(act):
				_apply_joybind(act, jc, false)


func _apply_keybind(act: String, keycode: int, save_cfg: bool = true) -> void:
	for ev: InputEvent in InputMap.action_get_events(act):
		if ev is InputEventKey:
			InputMap.action_erase_event(act, ev)
	var ke := InputEventKey.new()
	ke.physical_keycode = keycode as Key
	InputMap.action_add_event(act, ke)
	if save_cfg:
		var cfg := ConfigFile.new()
		cfg.load(KEYBINDS_PATH)
		cfg.set_value("keys", act, keycode)
		cfg.save(KEYBINDS_PATH)
	_refresh_rebind_labels()


func _apply_joybind(act: String, btn_idx: int, save_cfg: bool = true) -> void:
	for ev: InputEvent in InputMap.action_get_events(act):
		if ev is InputEventJoypadButton:
			InputMap.action_erase_event(act, ev)
	if btn_idx >= 0:
		var jb := InputEventJoypadButton.new()
		jb.button_index = btn_idx as JoyButton
		InputMap.action_add_event(act, jb)
	if save_cfg:
		var cfg := ConfigFile.new()
		cfg.load(KEYBINDS_PATH)
		cfg.set_value("joy", act, btn_idx)
		cfg.save(KEYBINDS_PATH)
	_refresh_rebind_labels()


func _joy_btn_name(idx: int) -> String:
	match idx:
		JOY_BUTTON_A: return "Pad: A"
		JOY_BUTTON_B: return "Pad: B"
		JOY_BUTTON_X: return "Pad: X"
		JOY_BUTTON_Y: return "Pad: Y"
		JOY_BUTTON_LEFT_SHOULDER: return "Pad: LB"
		JOY_BUTTON_RIGHT_SHOULDER: return "Pad: RB"
		JOY_BUTTON_LEFT_STICK: return "Pad: L3"
		JOY_BUTTON_RIGHT_STICK: return "Pad: R3"
		JOY_BUTTON_DPAD_UP: return "Pad: Up"
		JOY_BUTTON_DPAD_DOWN: return "Pad: Down"
		JOY_BUTTON_DPAD_LEFT: return "Pad: Left"
		JOY_BUTTON_DPAD_RIGHT: return "Pad: Right"
		JOY_BUTTON_START: return "Pad: Start"
		JOY_BUTTON_BACK: return "Pad: Back"
		_: return "Pad: B%d" % idx


func _update_pad_status() -> void:
	if not is_instance_valid(_pad_status_lbl):
		return
	var pads := Input.get_connected_joypads()
	if pads.size() > 0:
		_pad_status_lbl.text = "Controller Detected: %s (Right Stick: Camera, RT: Attack)" % Input.get_joy_name(pads[0])
		_pad_status_lbl.modulate = Color(0.45, 0.95, 0.55)
	else:
		_pad_status_lbl.text = "Controller: Not Detected (plug in any gamepad)"
		_pad_status_lbl.modulate = Color(0.75, 0.78, 0.84)


func _refresh_rebind_labels() -> void:
	for act: String in _rebind_btns.keys():
		var b := _rebind_btns[act] as Button
		if is_instance_valid(b):
			var key_txt := "Unbound"
			for ev: InputEvent in InputMap.action_get_events(act):
				if ev is InputEventKey:
					key_txt = OS.get_keycode_string((ev as InputEventKey).physical_keycode)
					break
			b.text = key_txt
	for act: String in _joy_rebind_btns.keys():
		var jb_btn := _joy_rebind_btns[act] as Button
		if is_instance_valid(jb_btn):
			var j_txt := "L-Stick" if act.begins_with("move_") else "Pad: None"
			for ev: InputEvent in InputMap.action_get_events(act):
				if ev is InputEventJoypadButton:
					j_txt = _joy_btn_name((ev as InputEventJoypadButton).button_index)
					break
			jb_btn.text = j_txt


func _start_rebind(act: String) -> void:
	_rebinding_joy = ""
	_rebinding_action = act
	if _rebind_btns.has(act) and is_instance_valid(_rebind_btns[act]):
		(_rebind_btns[act] as Button).text = "Press key..."


func _start_joy_rebind(act: String) -> void:
	_rebinding_action = ""
	_rebinding_joy = act
	if _joy_rebind_btns.has(act) and is_instance_valid(_joy_rebind_btns[act]):
		(_joy_rebind_btns[act] as Button).text = "Press Pad..."


func _reset_default_keybinds() -> void:
	for entry: Array in ALL_REBIND_ACTIONS:
		_apply_keybind(entry[0], int(entry[2]), false)
		_apply_joybind(entry[0], int(entry[3]), false)
	if FileAccess.file_exists(KEYBINDS_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(KEYBINDS_PATH))


func _input(event: InputEvent) -> void:
	if _rebinding_action != "" and event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo:
			if ke.physical_keycode != KEY_ESCAPE:
				_apply_keybind(_rebinding_action, ke.physical_keycode, true)
			else:
				_refresh_rebind_labels()
			_rebinding_action = ""
			get_viewport().set_input_as_handled()
	elif _rebinding_joy != "" and event is InputEventJoypadButton:
		var jb := event as InputEventJoypadButton
		if jb.pressed:
			_apply_joybind(_rebinding_joy, jb.button_index, true)
			_rebinding_joy = ""
			get_viewport().set_input_as_handled()


func _create_dark_fantasy_theme() -> Theme:
	var th := Theme.new()
	th.default_font_size = 16

	# Dark Obsidian Panel with Aged Gold Border
	var panel_sb := StyleBoxFlat.new()
	panel_sb.bg_color = Color(0.06, 0.05, 0.07, 0.92)
	panel_sb.border_color = Color(0.64, 0.48, 0.20, 0.95)
	panel_sb.set_border_width_all(2)
	panel_sb.set_corner_radius_all(6)
	th.set_stylebox("panel", "PanelContainer", panel_sb)

	# Styled Buttons (Normal / Hover / Pressed)
	var btn_norm := StyleBoxFlat.new()
	btn_norm.bg_color = Color(0.11, 0.09, 0.12, 0.95)
	btn_norm.border_color = Color(0.50, 0.38, 0.18, 0.9)
	btn_norm.set_border_width_all(1)
	btn_norm.set_corner_radius_all(4)
	btn_norm.set_content_margin_all(8)

	var btn_hover := btn_norm.duplicate() as StyleBoxFlat
	btn_hover.bg_color = Color(0.24, 0.10, 0.10, 0.98)
	btn_hover.border_color = Color(0.92, 0.68, 0.26, 1.0)

	var btn_press := btn_norm.duplicate() as StyleBoxFlat
	btn_press.bg_color = Color(0.35, 0.12, 0.10, 1.0)
	btn_press.border_color = Color(1.0, 0.80, 0.35, 1.0)

	var btn_focus := btn_hover.duplicate() as StyleBoxFlat
	btn_focus.border_color = Color(1.0, 0.86, 0.25, 1.0)
	btn_focus.set_border_width_all(3)

	th.set_stylebox("normal", "Button", btn_norm)
	th.set_stylebox("hover", "Button", btn_hover)
	th.set_stylebox("focus", "Button", btn_focus)
	th.set_stylebox("pressed", "Button", btn_press)
	th.set_stylebox("normal", "OptionButton", btn_norm)
	th.set_stylebox("hover", "OptionButton", btn_hover)
	th.set_stylebox("focus", "OptionButton", btn_focus)
	th.set_color("font_color", "Button", Color(0.92, 0.89, 0.82))
	th.set_color("font_hover_color", "Button", Color(1.0, 0.90, 0.55))
	th.set_color("font_focus_color", "Button", Color(1.0, 0.90, 0.55))

	# Progress Bar Background
	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color(0.05, 0.04, 0.05, 0.95)
	bar_bg.border_color = Color(0.45, 0.35, 0.18, 0.85)
	bar_bg.set_border_width_all(1)
	bar_bg.set_corner_radius_all(3)
	th.set_stylebox("background", "ProgressBar", bar_bg)
	return th


func _run_splash_screen() -> void:
	_splash_root.visible = true
	_home_root.visible = false
	var vbox := _splash_root.get_node("Center/VBox") as VBoxContainer
	vbox.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(vbox, "modulate:a", 1.0, 0.7)
	tw.tween_interval(1.1)
	tw.tween_property(_splash_root, "modulate:a", 0.0, 0.55)
	tw.tween_callback(_finish_splash)


func _focus_first_button(node: Node) -> bool:
	if not is_instance_valid(node):
		return false
	if node is Control and not (node as Control).visible:
		return false
	if node is BaseButton:
		var b := node as BaseButton
		if not b.disabled:
			b.grab_focus()
			return true
	for ch: Node in node.get_children():
		if _focus_first_button(ch):
			return true
	return false


func _finish_splash() -> void:
	if not _splash_root.visible:
		return
	_splash_root.visible = false
	_home_root.visible = true
	_focus_first_button(_home_root)


func _process(delta: float) -> void:
	if _target_panel and _target_panel.visible:
		_target_timer -= delta
		if not is_instance_valid(_target_enemy) or _target_timer <= 0.0 or _target_enemy.get("hp") <= 0.0:
			_target_panel.visible = false
		else:
			_target_hp_bar.max_value = _target_enemy.get("max_hp")
			_target_hp_bar.value = _target_enemy.get("hp")


func _unhandled_input(event: InputEvent) -> void:
	if _splash_root and _splash_root.visible:
		if (event is InputEventKey and event.pressed) or (event is InputEventMouseButton and event.pressed) or (event is InputEventJoypadButton and event.pressed):
			_finish_splash()
			return

	if _loading_root and _loading_root.visible and _loading_ready:
		if (event is InputEventKey and event.pressed) or (event is InputEventMouseButton and event.pressed) or (event is InputEventJoypadButton and event.pressed):
			_finish_loading_screen()
			return

	if event is InputEventKey or event is InputEventJoypadButton:
		var is_pressed := (event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo) or (event is InputEventJoypadButton and (event as InputEventJoypadButton).pressed)
		if is_pressed and event.is_action_pressed("toggle_stats") and _gameplay_root and _gameplay_root.visible:
			if not _shop_panel.visible and not _dialogue_panel.visible and not _pause_panel.visible and not _death_panel.visible and not _victory_panel.visible:
				_toggle_stats_panel()
			return
		if is_pressed and event.is_action_pressed("toggle_map") and _gameplay_root and _gameplay_root.visible:
			if _minimap:
				_minimap.toggle_full_map()
			return
		if event is InputEventJoypadButton and (event as InputEventJoypadButton).pressed:
			var jb := event as InputEventJoypadButton
			if jb.button_index == JOY_BUTTON_START and _gameplay_root and _gameplay_root.visible:
				_toggle_pause()
				return
			if jb.button_index == JOY_BUTTON_B:
				if _diff_root.visible:
					_diff_root.visible = false; _home_root.visible = true; _focus_first_button(_home_root); return
				if _options_root.visible:
					_close_options(false); return
				if _shop_panel.visible:
					_close_shop(); return
				if _stats_panel and _stats_panel.visible:
					_toggle_stats_panel(); return
				if _minimap and bool(_minimap.get("_full_map_open")):
					_minimap.toggle_full_map(); return
				if _dialogue_panel.visible:
					_close_dialogue(); return
				if _pause_panel.visible:
					_toggle_pause(); return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and ke.physical_keycode == KEY_ESCAPE:
			if _home_root.visible:
				return
			if _diff_root.visible:
				_diff_root.visible = false
				_home_root.visible = true
				return
			if _options_root.visible:
				_close_options(false)
				return
			if _shop_panel.visible:
				_close_shop()
				return
			if _stats_panel and _stats_panel.visible:
				_toggle_stats_panel()
				return
			if _minimap and bool(_minimap.get("_full_map_open")):
				_minimap.toggle_full_map()
				return
			if _dialogue_panel.visible:
				_close_dialogue()
				return
			if _death_panel.visible or _victory_panel.visible:
				return
			_toggle_pause()


func bind_game(controller: Node, player: CharacterBody3D, music: AudioStreamPlayer) -> void:
	_controller = controller
	_player = player
	_music = music
	_player.stats_changed.connect(_on_stats_changed)
	_player.xp_changed.connect(_on_xp_changed)
	_player.level_up.connect(_on_level_up)
	_player.cooldowns_updated.connect(_on_cooldowns_updated)
	_player.combo_changed.connect(_on_combo_changed)
	_player.interact_prompt_changed.connect(_on_prompt_changed)
	_player.target_hit.connect(_on_target_hit)
	_player.open_shop_requested.connect(open_shop)
	_player.player_died.connect(_on_player_died)

	if _controller.has_method("has_save_file"):
		_continue_btn.visible = _controller.has_save_file()
	if _minimap:
		_minimap.bind_player(_player)


func set_quest_text(txt: String) -> void:
	if _quest_label:
		_quest_label.text = txt


func show_victory(total_gold: int, play_time: float, kills: int) -> void:
	var mins := int(floor(play_time / 60.0))
	var secs := int(play_time) % 60
	_victory_label.text = "DREAD LORD MALAKOR SLAIN!\nTime: %02d:%02d  |  Guards Slain: %d\nTotal Gold Plundered: %d" % [mins, secs, kills, total_gold]
	_victory_panel.visible = true
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_focus_first_button(_victory_panel)


var _opening_cine_root: Control = null
var _opening_cine_tw: Tween = null


func show_opening_cinematic(on_skip: Callable) -> void:
	if _gameplay_root:
		_gameplay_root.visible = false
	if is_instance_valid(_opening_cine_root):
		_opening_cine_root.queue_free()

	var cine := Control.new()
	cine.name = "OpeningCinematicOverlay"
	cine.set_anchors_preset(Control.PRESET_FULL_RECT)
	cine.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(cine)
	_opening_cine_root = cine

	var top_bar := ColorRect.new()
	top_bar.color = Color(0.02, 0.01, 0.03, 0.96)
	top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_bar.custom_minimum_size = Vector2(0, 86)
	cine.add_child(top_bar)

	var bot_bar := ColorRect.new()
	bot_bar.color = Color(0.02, 0.01, 0.03, 0.96)
	bot_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bot_bar.offset_top = -126
	cine.add_child(bot_bar)

	var sub_lbl := Label.new()
	sub_lbl.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	sub_lbl.offset_top = -114; sub_lbl.offset_bottom = -16
	sub_lbl.offset_left = 80; sub_lbl.offset_right = -80
	sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub_lbl.add_theme_font_size_override("font_size", 24)
	sub_lbl.add_theme_color_override("font_color", Color(0.96, 0.86, 0.62))
	cine.add_child(sub_lbl)

	var skip_btn := Button.new()
	skip_btn.text = "Skip [Space / Click]"
	skip_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	skip_btn.offset_left = -210; skip_btn.offset_top = 22
	skip_btn.offset_right = -24; skip_btn.offset_bottom = 62
	skip_btn.theme = _ui_theme
	skip_btn.pressed.connect(on_skip)
	cine.add_child(skip_btn)

	var lines := [
		"Betrayed by the other goblins and cast out into the ash...",
		"Our hero was never like the rest — he refused to live in the shadows.",
		"Now he marches against the self-proclaimed 'righteous' Knights and Wizards...",
		"...to conquer the High Citadel and become the FIRST GOBLIN KING of the realm!"
	]
	sub_lbl.text = lines[0]
	sub_lbl.modulate.a = 0.0

	var tw := create_tween()
	_opening_cine_tw = tw
	for i: int in range(lines.size()):
		var txt: String = lines[i]
		tw.tween_callback(func() -> void: sub_lbl.text = txt)
		tw.tween_property(sub_lbl, "modulate:a", 1.0, 0.45)
		tw.tween_interval(2.2)
		tw.tween_property(sub_lbl, "modulate:a", 0.0, 0.4)


func hide_opening_cinematic() -> void:
	if _opening_cine_tw and _opening_cine_tw.is_running():
		_opening_cine_tw.kill()
	if is_instance_valid(_opening_cine_root):
		_opening_cine_root.queue_free()
		_opening_cine_root = null
	if _gameplay_root:
		_gameplay_root.visible = true


func show_boss_intro(title_txt: String, subtitle_txt: String, duration: float = 3.2) -> void:
	if _gameplay_root:
		_gameplay_root.visible = false
	var cine := Control.new()
	cine.name = "BossCinematicOverlay"
	cine.set_anchors_preset(Control.PRESET_FULL_RECT)
	cine.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(cine)

	var top_bar := ColorRect.new()
	top_bar.color = Color(0.02, 0.01, 0.03, 0.96)
	top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_bar.custom_minimum_size = Vector2(0, 82)
	cine.add_child(top_bar)

	var bot_bar := ColorRect.new()
	bot_bar.color = Color(0.02, 0.01, 0.03, 0.96)
	bot_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bot_bar.offset_top = -82
	cine.add_child(bot_bar)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	vbox.offset_top = -175
	vbox.offset_bottom = -92
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	cine.add_child(vbox)

	var lbl_t := Label.new()
	lbl_t.text = title_txt
	lbl_t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_t.add_theme_font_size_override("font_size", 42)
	lbl_t.add_theme_color_override("font_color", Color(0.95, 0.72, 0.24))
	vbox.add_child(lbl_t)

	var lbl_s := Label.new()
	lbl_s.text = subtitle_txt
	lbl_s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_s.add_theme_font_size_override("font_size", 20)
	lbl_s.add_theme_color_override("font_color", Color(0.84, 0.78, 0.74))
	vbox.add_child(lbl_s)

	cine.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(cine, "modulate:a", 1.0, 0.45)
	tw.tween_interval(maxf(0.5, duration - 0.95))
	tw.tween_property(cine, "modulate:a", 0.0, 0.5)
	tw.tween_callback(func() -> void:
		cine.queue_free()
		if _gameplay_root:
			_gameplay_root.visible = true
	)


func open_shop() -> void:
	if not _gameplay_root.visible or _death_panel.visible or _victory_panel.visible:
		return
	get_tree().paused = true
	_shop_gold_lbl.text = "Your Gold: %d" % _player.gold
	_refresh_shop_buttons()
	_shop_panel.visible = true
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_focus_first_button(_shop_panel)


func _close_shop() -> void:
	_shop_panel.visible = false
	get_tree().paused = false
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func show_dialogue(speaker: String, body_txt: String) -> void:
	if not _gameplay_root.visible or _death_panel.visible or _victory_panel.visible:
		return
	get_tree().paused = true
	_dialogue_speaker_lbl.text = speaker
	_dialogue_body_lbl.text = body_txt
	_dialogue_panel.visible = true
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_focus_first_button(_dialogue_panel)


func _close_dialogue() -> void:
	_dialogue_panel.visible = false
	get_tree().paused = false
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _buy(cost: int, kind: String) -> void:
	if _player and _player.buy_upgrade(cost, kind):
		_shop_gold_lbl.text = "Your Gold: %d" % _player.gold
		_refresh_shop_buttons()
		if _controller and _controller.has_method("save_game"):
			_controller.save_game()


func _refresh_shop_buttons() -> void:
	if not _player:
		return
	var dlv := int(_player.get("shop_dmg_lv"))
	var alv := int(_player.get("shop_armor_lv"))
	var slv := int(_player.get("shop_stamina_lv"))
	if _shop_btn_dmg:
		_shop_btn_dmg.disabled = dlv >= 5
		_shop_btn_dmg.text = "Sharpen Blade [MAX Lv.5]" if dlv >= 5 else "Sharpen Blade (+8 Dmg) [Lv.%d/5] - 40G" % dlv
	if _shop_btn_armor:
		_shop_btn_armor.disabled = alv >= 5
		_shop_btn_armor.text = "Iron Armor [MAX Lv.5]" if alv >= 5 else "Iron Armor (+30 HP) [Lv.%d/5] - 50G" % alv
	if _shop_btn_stamina:
		_shop_btn_stamina.disabled = slv >= 5
		_shop_btn_stamina.text = "Quick Stamina [MAX Lv.5]" if slv >= 5 else "Quick Stamina (+30 Stam) [Lv.%d/5] - 35G" % slv


func _open_difficulty_screen() -> void:
	_home_root.visible = false
	_diff_root.visible = true
	_focus_first_button(_diff_root)


# Select difficulty preset and visually highlight the active button
func _select_difficulty(diff: String, desc: String) -> void:
	_selected_diff = diff
	_diff_desc_lbl.text = desc
	_refresh_diff_highlights()


func _refresh_diff_highlights() -> void:
	var hl := StyleBoxFlat.new()
	hl.bg_color = Color(0.28, 0.20, 0.07, 0.96)
	hl.border_color = Color(1.0, 0.82, 0.24)
	hl.set_border_width_all(3)
	hl.set_corner_radius_all(6)
	for k: String in _diff_btns.keys():
		var b := _diff_btns[k] as Button
		if not is_instance_valid(b):
			continue
		if k == _selected_diff:
			b.add_theme_stylebox_override("normal", hl)
			b.add_theme_stylebox_override("hover", hl)
			b.add_theme_color_override("font_color", Color(1.0, 0.88, 0.35))
		else:
			b.remove_theme_stylebox_override("normal")
			b.remove_theme_stylebox_override("hover")
			b.remove_theme_color_override("font_color")


func _start_loading_screen(is_continue: bool) -> void:
	_loading_is_continue = is_continue
	_loading_ready = false
	_home_root.visible = false
	_diff_root.visible = false
	_loading_root.visible = true
	_loading_root.modulate.a = 1.0

	var l1 := _loading_root.get_node("Center/VBox/Line1") as Label
	var l2 := _loading_root.get_node("Center/VBox/Line2") as Label
	var l3 := _loading_root.get_node("Center/VBox/Line3") as Label
	var l_click := _loading_root.get_node("Center/VBox/ClickLbl") as Label
	l1.modulate.a = 0.0; l2.modulate.a = 0.0; l3.modulate.a = 0.0; l_click.modulate.a = 0.0

	var tw := create_tween()
	tw.tween_property(l1, "modulate:a", 1.0, 0.7)
	tw.tween_interval(0.55)
	tw.tween_property(l2, "modulate:a", 1.0, 0.7)
	tw.tween_interval(0.55)
	tw.tween_property(l3, "modulate:a", 1.0, 0.7)
	tw.tween_callback(func(): _loading_ready = true)
	tw.tween_property(l_click, "modulate:a", 1.0, 0.5)


func _finish_loading_screen() -> void:
	_loading_ready = false
	_loading_root.visible = false
	_gameplay_root.visible = true
	if _loading_is_continue:
		if _controller and _controller.has_method("continue_saved_game"):
			_controller.continue_saved_game(_selected_diff, _selected_slot)
	else:
		if _controller and _controller.has_method("start_new_game"):
			_controller.start_new_game(_selected_diff, _selected_slot)
		if _controller and _controller.has_method("play_opening_cinematic"):
			_controller.play_opening_cinematic()


func _open_options(from_where: String) -> void:
	_options_return_to = from_where
	_home_root.visible = false
	_pause_panel.visible = false
	_options_root.visible = true
	_show_options_tab(0)
	_focus_first_button(_options_root)


func _show_options_tab(idx: int) -> void:
	_tab_display.visible = idx == 0
	_tab_audio.visible = idx == 1
	_tab_controls.visible = idx == 2


func _close_options(apply: bool) -> void:
	_options_root.visible = false
	if apply:
		var font_sz := 14 if _font_select.selected == 0 else (20 if _font_select.selected == 2 else 16)
		_ui_theme.default_font_size = font_sz
		_muted = _mute_check.button_pressed
		_mute_btn.text = "Music: OFF" if _muted else "Music: ON"
		if _controller and _controller.has_method("save_settings"):
			_controller.save_settings(_music_slider.value, _sfx_slider.value, _sens_slider.value, _fs_check.button_pressed, font_sz, _muted, _gfx_select.selected)
	if _options_return_to == "home":
		_home_root.visible = true
		_focus_first_button(_home_root)
	else:
		_pause_panel.visible = true
		_focus_first_button(_pause_panel)


func _on_font_changed(idx: int) -> void:
	_ui_theme.default_font_size = 14 if idx == 0 else (20 if idx == 2 else 16)


func _on_combo_changed(combo_count: int) -> void:
	if combo_count >= 2:
		_combo_label.text = "COMBO x%d!" % combo_count
		_combo_label.visible = true
	else:
		_combo_label.visible = false


func _on_target_hit(enemy: Node3D) -> void:
	_target_enemy = enemy
	_target_timer = 5.0
	var ename: String = enemy.get("enemy_name")
	if enemy.get("is_final_boss"):
		ename = "[FINAL BOSS] " + ename
	elif enemy.get("is_boss"):
		ename = "[BOSS] " + ename
	_target_name_lbl.text = ename
	_target_hp_bar.max_value = enemy.get("max_hp")
	_target_hp_bar.value = enemy.get("hp")
	_target_panel.visible = true


func _on_stats_changed(hp: float, max_hp: float, stm: float, max_stm: float, gold: int, has_key: bool) -> void:
	_hp_bar.max_value = max_hp
	_hp_bar.value = hp
	_hp_label.text = "HP: %d / %d" % [int(ceil(hp)), int(max_hp)]

	_stm_bar.max_value = max_stm
	_stm_bar.value = stm
	_stm_label.text = "Stamina: %d / %d" % [int(stm), int(max_stm)]

	var has_sanctum := _player != null and bool(_player.get_meta("has_sanctum_key", false))
	var key_str := "YES" if (has_key or has_sanctum) else "No"
	_loot_label.text = "Gold: %d   |   Sanctum Key: %s" % [gold, key_str]


func _on_xp_changed(cur_xp: int, xp_needed: int, lvl: int) -> void:
	if not _xp_bar or not _xp_label:
		return
	if lvl >= 10 or xp_needed <= 0:
		_xp_bar.max_value = 100
		_xp_bar.value = 100
		_xp_label.text = "LEVEL 10 (MAX)"
	else:
		_xp_bar.max_value = xp_needed
		_xp_bar.value = cur_xp
		_xp_label.text = "Lv. %d   —   XP: %d / %d" % [lvl, cur_xp, xp_needed]


func _on_level_up(new_lvl: int) -> void:
	var banner := Label.new()
	banner.text = "LEVEL UP!  Level %d  (+10 HP, +6 Stamina, +2.5 Dmg)" % new_lvl
	banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	banner.offset_left = -280; banner.offset_right = 280
	banner.offset_top = 88; banner.offset_bottom = 132
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.add_theme_font_size_override("font_size", 24)
	banner.add_theme_color_override("font_color", Color(0.98, 0.82, 0.24))
	_gameplay_root.add_child(banner)
	var tw := create_tween()
	tw.tween_interval(1.8)
	tw.tween_property(banner, "modulate:a", 0.0, 0.8)
	tw.tween_callback(banner.queue_free)


func _on_cooldowns_updated(cd1: float, _m1: float, cd2: float, _m2: float, cd3: float, _m3: float, _cd4: float, _m4: float, cd5: float, _m5: float) -> void:
	if _skill_labels.size() < 4:
		return
	_skill_labels[0].text = "[1 / F]\nCleave" if cd1 <= 0.0 else "[1 / F]\n%.1fs" % cd1
	_skill_labels[1].text = "[2]\nWhirlwind" if cd2 <= 0.0 else "[2]\n%.1fs" % cd2
	_skill_labels[2].text = "[3]\nHeal" if cd3 <= 0.0 else "[3]\n%.1fs" % cd3
	_skill_labels[3].text = "[Q / Ctrl]\nDodge" if cd5 <= 0.0 else "[Q / Ctrl]\n%.1fs" % cd5


func _on_prompt_changed(prompt_text: String) -> void:
	_prompt_label.text = prompt_text
	_prompt_label.visible = prompt_text != ""


func _on_player_died() -> void:
	_death_panel.visible = true
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_focus_first_button(_death_panel)


# Display temporary loot banner near top of gameplay HUD
func show_loot_toast(msg: String) -> void:
	if not _gameplay_root:
		return
	var toast := Label.new()
	toast.text = msg
	toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	toast.offset_left = -260; toast.offset_right = 260
	toast.offset_top = 138; toast.offset_bottom = 172
	toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast.add_theme_font_size_override("font_size", 18)
	toast.add_theme_color_override("font_color", Color(1.0, 0.86, 0.28))
	_gameplay_root.add_child(toast)
	var tw := create_tween()
	tw.tween_interval(1.6)
	tw.tween_property(toast, "modulate:a", 0.0, 0.7)
	tw.tween_callback(toast.queue_free)


# Teleport player back to Village spawn point and unpause
func _on_return_to_spawn_pressed() -> void:
	if _player and is_instance_valid(_player):
		var sp: Variant = _player.get("_spawn_pos")
		if sp is Vector3:
			_player.global_position = (sp as Vector3) + Vector3(0, 0.4, 0)
			_player.velocity = Vector3.ZERO
	_toggle_pause()


func _toggle_pause() -> void:
	var paused := not get_tree().paused
	get_tree().paused = paused
	_pause_panel.visible = paused
	if paused:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		_focus_first_button(_pause_panel)
	else:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _on_resume_pressed() -> void:
	_toggle_pause()


func _on_mute_pressed() -> void:
	_muted = not _muted
	_mute_check.button_pressed = _muted
	if _music:
		_music.volume_db = -80.0 if _muted else -6.0
		_music.stream_paused = _muted
	_mute_btn.text = "Music: OFF" if _muted else "Music: ON"


func _on_restart_pressed() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()


func _on_respawn_pressed() -> void:
	_death_panel.visible = false
	if _player and _player.has_method("respawn"):
		_player.respawn()


func _on_continue_pressed() -> void:
	_victory_panel.visible = false


func _build_ui() -> void:
	for c in get_children():
		c.queue_free()

	_build_gameplay_hud()
	_build_splash_screen()
	_build_zomboid_home_screen()
	_build_difficulty_screen()
	_build_loading_screen()
	_build_zomboid_options()
	_build_modals()


func _build_gameplay_hud() -> void:
	_gameplay_root = Control.new()
	_gameplay_root.theme = _ui_theme
	_gameplay_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_gameplay_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gameplay_root.visible = false
	add_child(_gameplay_root)

	var tl := PanelContainer.new(); tl.position = Vector2(16, 16); tl.custom_minimum_size = Vector2(290, 0)
	_gameplay_root.add_child(tl)
	var tl_box := VBoxContainer.new(); tl_box.add_theme_constant_override("separation", 6); tl.add_child(_pad(tl_box, 10))

	_hp_bar = _make_bar(Color(0.75, 0.14, 0.14), 260)
	_hp_label = Label.new(); _hp_label.text = "HP: 100 / 100"; _hp_bar.add_child(_center_label(_hp_label))
	tl_box.add_child(_hp_bar)

	_stm_bar = _make_bar(Color(0.78, 0.56, 0.14), 260)
	_stm_label = Label.new(); _stm_label.text = "Stamina: 100 / 100"; _stm_bar.add_child(_center_label(_stm_label))
	tl_box.add_child(_stm_bar)

	_loot_label = Label.new(); _loot_label.text = "Gold: 0   |   Sanctum Key: No"; tl_box.add_child(_loot_label)

	var ctrl := Label.new()
	ctrl.text = "WASD: Move | L-Click: Basic Combo | Tab/M-Click: Lock-On\nShift/R: Run | Space: Jump | Ctrl: Dodge | E: Interact"
	ctrl.add_theme_font_size_override("font_size", 11); ctrl.modulate = Color(0.82, 0.82, 0.82)
	tl_box.add_child(ctrl)

	_target_panel = PanelContainer.new(); _target_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_target_panel.offset_left = -150; _target_panel.offset_top = 16; _target_panel.offset_right = 150; _target_panel.offset_bottom = 76
	_target_panel.visible = false; _gameplay_root.add_child(_target_panel)
	var t_box := VBoxContainer.new(); t_box.add_theme_constant_override("separation", 4); _target_panel.add_child(_pad(t_box, 8))
	_target_name_lbl = Label.new(); _target_name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_target_hp_bar = _make_bar(Color(0.82, 0.18, 0.18), 270)
	t_box.add_child(_target_name_lbl); t_box.add_child(_target_hp_bar)

	var quest_panel := PanelContainer.new(); quest_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	quest_panel.offset_left = -350; quest_panel.offset_top = 16; quest_panel.offset_right = -16; quest_panel.offset_bottom = 240
	_gameplay_root.add_child(quest_panel)
	_quest_label = Label.new(); _quest_label.text = "QUEST: Siege of the Keep"; quest_panel.add_child(_pad(_quest_label, 10))

	_minimap = MINIMAP_SCRIPT.new()
	_minimap.set_anchors_preset(Control.PRESET_FULL_RECT)
	_minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gameplay_root.add_child(_minimap)

	var bc := HBoxContainer.new(); bc.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bc.offset_left = -245; bc.offset_top = -84; bc.offset_right = 245; bc.offset_bottom = -16
	bc.add_theme_constant_override("separation", 10); _gameplay_root.add_child(bc)

	_xp_bar = _make_bar(Color(0.46, 0.20, 0.72), 490)
	_xp_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_xp_bar.offset_left = -245; _xp_bar.offset_top = -108; _xp_bar.offset_right = 245; _xp_bar.offset_bottom = -90
	_xp_label = Label.new(); _xp_label.text = "Lv. 1   —   XP: 0 / 120"
	_xp_bar.add_child(_center_label(_xp_label))
	_gameplay_root.add_child(_xp_bar)

	for title: String in ["[1 / F]\nCleave", "[2]\nWhirlwind", "[3]\nHeal", "[Q / Ctrl]\nDodge"]:
		var slot := PanelContainer.new(); slot.custom_minimum_size = Vector2(114, 64)
		var lbl := Label.new(); lbl.text = title
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		slot.add_child(lbl); bc.add_child(slot); _skill_labels.append(lbl)

	_combo_label = Label.new(); _combo_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_combo_label.offset_left = -150; _combo_label.offset_top = -170; _combo_label.offset_right = 150; _combo_label.offset_bottom = -135
	_combo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; _combo_label.add_theme_font_size_override("font_size", 22)
	_combo_label.modulate = Color(1.0, 0.72, 0.18); _combo_label.visible = false; _gameplay_root.add_child(_combo_label)

	_prompt_label = Label.new(); _prompt_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt_label.offset_left = -260; _prompt_label.offset_top = -132; _prompt_label.offset_right = 260; _prompt_label.offset_bottom = -98
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; _prompt_label.add_theme_font_size_override("font_size", 18)
	_prompt_label.modulate = Color(1.0, 0.88, 0.45); _prompt_label.visible = false; _gameplay_root.add_child(_prompt_label)


func _build_splash_screen() -> void:
	_splash_root = ColorRect.new()
	_splash_root.color = Color(0.03, 0.03, 0.04, 1.0)
	_splash_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new(); center.name = "Center"; center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_splash_root.add_child(center)
	var sv := VBoxContainer.new(); sv.name = "VBox"; sv.add_theme_constant_override("separation", 10); center.add_child(sv)
	var s1 := Label.new(); s1.text = "KILLER GOBLIN STUDIOS"; s1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	s1.add_theme_font_size_override("font_size", 34); s1.modulate = Color(0.85, 0.22, 0.18)
	var s2 := Label.new(); s2.text = "PRESENTS"; s2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	s2.add_theme_font_size_override("font_size", 16); s2.modulate = Color(0.75, 0.75, 0.78)
	sv.add_child(s1); sv.add_child(s2)
	add_child(_splash_root)


func _build_zomboid_home_screen() -> void:
	_home_root = Control.new()
	_home_root.theme = _ui_theme
	_home_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_home_root.visible = false
	add_child(_home_root)

	# Dark left-side vignette panel (classic Zomboid menu feel)
	var left_bg := ColorRect.new()
	left_bg.color = Color(0.03, 0.03, 0.04, 0.76)
	left_bg.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	left_bg.offset_right = 430
	_home_root.add_child(left_bg)

	var vbox := VBoxContainer.new()
	vbox.position = Vector2(54, 70)
	vbox.custom_minimum_size = Vector2(320, 0)
	vbox.add_theme_constant_override("separation", 14)
	_home_root.add_child(vbox)

	var title := Label.new()
	title.text = "KILLER\nGOBLIN"
	title.add_theme_font_size_override("font_size", 54)
	title.modulate = Color(0.92, 0.22, 0.16)
	vbox.add_child(title)

	var sub := Label.new()
	sub.text = "SIEGE OF THE IRON KEEP"
	sub.add_theme_font_size_override("font_size", 15)
	sub.modulate = Color(0.78, 0.78, 0.80)
	vbox.add_child(sub)

	var spacer := Control.new(); spacer.custom_minimum_size = Vector2(0, 26); vbox.add_child(spacer)

	var b_solo := _make_zomboid_menu_btn("NEW")
	b_solo.pressed.connect(_open_difficulty_screen)
	vbox.add_child(b_solo)

	_continue_btn = _make_zomboid_menu_btn("CONTINUE")
	_continue_btn.visible = false
	_continue_btn.pressed.connect(_open_slot_picker.bind("load"))
	vbox.add_child(_continue_btn)

	var b_opt := _make_zomboid_menu_btn("OPTIONS")
	b_opt.pressed.connect(_open_options.bind("home"))
	vbox.add_child(b_opt)

	var b_quit := _make_zomboid_menu_btn("QUIT")
	b_quit.pressed.connect(func(): get_tree().quit())
	vbox.add_child(b_quit)

	var ver := Label.new()
	ver.text = "Build 1.0  |  Dark Fantasy Edition"
	ver.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	ver.offset_left = -260; ver.offset_top = -34; ver.offset_right = -18; ver.offset_bottom = -12
	ver.modulate = Color(0.65, 0.65, 0.68)
	_home_root.add_child(ver)


func _make_zomboid_menu_btn(txt: String) -> Button:
	var btn := Button.new()
	btn.text = txt
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.flat = true
	btn.add_theme_font_size_override("font_size", 26)
	btn.add_theme_color_override("font_color", Color(0.88, 0.88, 0.90))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.35, 0.25))
	return btn


func _build_difficulty_screen() -> void:
	_diff_root = Control.new()
	_diff_root.theme = _ui_theme
	_diff_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_diff_root.visible = false
	add_child(_diff_root)

	var bg := ColorRect.new(); bg.color = Color(0.03, 0.03, 0.04, 0.82); bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_diff_root.add_child(bg)

	var panel := PanelContainer.new(); panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -260; panel.offset_top = -200; panel.offset_right = 260; panel.offset_bottom = 200
	_diff_root.add_child(panel)

	var box := VBoxContainer.new(); box.add_theme_constant_override("separation", 12)
	panel.add_child(_pad(box, 24))

	var h := Label.new(); h.text = "CHOOSE YOUR FATE"; h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	h.add_theme_font_size_override("font_size", 24); h.modulate = Color(0.92, 0.28, 0.22)
	box.add_child(h)

	var b_easy := Button.new(); b_easy.text = "BUILDER (Easy) — Forgiving Combat"
	b_easy.pressed.connect(_select_difficulty.bind("easy", "Enemies deal 35% less damage and have 30% less HP."))
	var b_norm := Button.new(); b_norm.text = "SURVIVOR (Normal) — The Intended Siege"
	b_norm.pressed.connect(_select_difficulty.bind("normal", "Balanced dark-fantasy combat. Watch for enemy telegraphs."))
	var b_hard := Button.new(); b_hard.text = "APOCALYPSE (Hard) — Brutal & +50% Gold"
	b_hard.pressed.connect(_select_difficulty.bind("hard", "Ruthless Knights (+45% HP, +50% Damage), +50% Gold rewards."))
	_diff_btns = {"easy": b_easy, "normal": b_norm, "hard": b_hard}

	box.add_child(b_easy); box.add_child(b_norm); box.add_child(b_hard)
	_refresh_diff_highlights()

	_diff_desc_lbl = Label.new()
	_diff_desc_lbl.text = "Balanced dark-fantasy combat. Watch for enemy telegraphs."
	_diff_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_diff_desc_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_diff_desc_lbl.modulate = Color(0.8, 0.8, 0.82)
	box.add_child(_diff_desc_lbl)

	var row := HBoxContainer.new(); row.add_theme_constant_override("separation", 14); row.alignment = BoxContainer.ALIGNMENT_CENTER
	var b_back := Button.new(); b_back.text = "BACK"; b_back.custom_minimum_size = Vector2(140, 42)
	b_back.pressed.connect(func(): _diff_root.visible = false; _home_root.visible = true)
	var b_go := Button.new(); b_go.text = "BEGIN SIEGE"; b_go.custom_minimum_size = Vector2(180, 42)
	b_go.pressed.connect(_open_slot_picker.bind("new"))
	row.add_child(b_back); row.add_child(b_go)
	box.add_child(row)


func _build_loading_screen() -> void:
	_loading_root = ColorRect.new()
	_loading_root.color = Color(0.0, 0.0, 0.0, 1.0)
	_loading_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loading_root.visible = false
	add_child(_loading_root)

	var center := CenterContainer.new(); center.name = "Center"; center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loading_root.add_child(center)
	var v := VBoxContainer.new(); v.name = "VBox"; v.add_theme_constant_override("separation", 22); center.add_child(v)

	var l1 := Label.new(); l1.name = "Line1"; l1.text = "THESE ARE THE DARK AGES."
	l1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; l1.add_theme_font_size_override("font_size", 28)
	var l2 := Label.new(); l2.name = "Line2"; l2.text = "THE IRON KEEP STANDS UNBROKEN.\nNO GOBLIN HAS EVER RETURNED."
	l2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; l2.add_theme_font_size_override("font_size", 22); l2.modulate = Color(0.8, 0.8, 0.82)
	var l3 := Label.new(); l3.name = "Line3"; l3.text = "THIS IS HOW YOU CONQUERED."
	l3.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; l3.add_theme_font_size_override("font_size", 32); l3.modulate = Color(0.92, 0.24, 0.18)
	var lc := Label.new(); lc.name = "ClickLbl"; lc.text = "CLICK OR PRESS ANY KEY TO START"
	lc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; lc.add_theme_font_size_override("font_size", 15); lc.modulate = Color(0.65, 0.65, 0.68)

	v.add_child(l1); v.add_child(l2); v.add_child(l3); v.add_child(lc)


func _build_zomboid_options() -> void:
	_options_root = Control.new()
	_options_root.theme = _ui_theme
	_options_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_options_root.visible = false
	add_child(_options_root)

	var bg := ColorRect.new(); bg.color = Color(0.03, 0.03, 0.04, 0.86); bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_options_root.add_child(bg)

	var panel := PanelContainer.new(); panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -280; panel.offset_top = -230; panel.offset_right = 280; panel.offset_bottom = 230
	_options_root.add_child(panel)

	var main_v := VBoxContainer.new(); main_v.add_theme_constant_override("separation", 14)
	panel.add_child(_pad(main_v, 20))

	var title := Label.new(); title.text = "OPTIONS"; title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	main_v.add_child(title)

	# Tabs Bar
	var tabs := HBoxContainer.new(); tabs.alignment = BoxContainer.ALIGNMENT_CENTER; tabs.add_theme_constant_override("separation", 10)
	var t_disp := Button.new(); t_disp.text = "DISPLAY"; t_disp.pressed.connect(_show_options_tab.bind(0))
	var t_aud := Button.new(); t_aud.text = "AUDIO"; t_aud.pressed.connect(_show_options_tab.bind(1))
	var t_ctrl := Button.new(); t_ctrl.text = "CONTROLS"; t_ctrl.pressed.connect(_show_options_tab.bind(2))
	tabs.add_child(t_disp); tabs.add_child(t_aud); tabs.add_child(t_ctrl)
	main_v.add_child(tabs)

	# Tab 0: Display & Font
	_tab_display = VBoxContainer.new(); (_tab_display as VBoxContainer).add_theme_constant_override("separation", 10)
	var f_lbl := Label.new(); f_lbl.text = "Font Size:"; _tab_display.add_child(f_lbl)
	_font_select = OptionButton.new()
	_font_select.add_item("Small (14px)"); _font_select.add_item("Medium (16px)"); _font_select.add_item("Large (20px)")
	_font_select.select(1); _font_select.item_selected.connect(_on_font_changed)
	_tab_display.add_child(_font_select)
	var g_lbl := Label.new(); g_lbl.text = "Graphics Quality:"; _tab_display.add_child(g_lbl)
	_gfx_select = OptionButton.new()
	_gfx_select.add_item("Low (Max FPS)"); _gfx_select.add_item("Medium (Balanced)"); _gfx_select.add_item("High (Full Shadows)")
	_gfx_select.select(1)
	_tab_display.add_child(_gfx_select)
	_fs_check = CheckButton.new(); _fs_check.text = "Fullscreen"; _tab_display.add_child(_fs_check)
	main_v.add_child(_tab_display)

	# Tab 1: Audio
	_tab_audio = VBoxContainer.new(); (_tab_audio as VBoxContainer).add_theme_constant_override("separation", 10); _tab_audio.visible = false
	_music_slider = _add_slider(_tab_audio, "Music Volume", 0.0, 1.0, 0.8)
	_sfx_slider = _add_slider(_tab_audio, "SFX Volume", 0.0, 1.0, 0.9)
	_mute_check = CheckButton.new(); _mute_check.text = "Mute All Audio"; _tab_audio.add_child(_mute_check)
	main_v.add_child(_tab_audio)

	# Tab 2: Controls (Full Interactive Keyboard & Controller Rebinding)
	_tab_controls = VBoxContainer.new(); (_tab_controls as VBoxContainer).add_theme_constant_override("separation", 6); _tab_controls.visible = false
	_sens_slider = _add_slider(_tab_controls, "Camera Sensitivity", 0.08, 0.6, 0.25)
	_pad_status_lbl = Label.new()
	_update_pad_status()
	_tab_controls.add_child(_pad_status_lbl)
	_rebind_btns.clear()
	_joy_rebind_btns.clear()
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(460, 185)
	var kb_box := VBoxContainer.new()
	kb_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kb_box.add_theme_constant_override("separation", 5)
	sc.add_child(kb_box)
	for entry: Array in ALL_REBIND_ACTIONS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var lbl := Label.new(); lbl.text = entry[1]; lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var btn := Button.new(); btn.custom_minimum_size = Vector2(105, 26)
		btn.pressed.connect(_start_rebind.bind(entry[0]))
		_rebind_btns[entry[0]] = btn
		var jbtn := Button.new(); jbtn.custom_minimum_size = Vector2(105, 26)
		jbtn.disabled = int(entry[3]) < 0
		jbtn.pressed.connect(_start_joy_rebind.bind(entry[0]))
		_joy_rebind_btns[entry[0]] = jbtn
		row.add_child(lbl); row.add_child(btn); row.add_child(jbtn)
		kb_box.add_child(row)
	_tab_controls.add_child(sc)
	_refresh_rebind_labels()
	var rst_keys := Button.new(); rst_keys.text = "Reset Default Keys & Pad"; rst_keys.pressed.connect(_reset_default_keybinds)
	_tab_controls.add_child(rst_keys)
	main_v.add_child(_tab_controls)

	var bot := HBoxContainer.new(); bot.alignment = BoxContainer.ALIGNMENT_CENTER; bot.add_theme_constant_override("separation", 16)
	var b_cancel := Button.new(); b_cancel.text = "CANCEL"; b_cancel.custom_minimum_size = Vector2(130, 38); b_cancel.pressed.connect(_close_options.bind(false))
	var b_apply := Button.new(); b_apply.text = "APPLY"; b_apply.custom_minimum_size = Vector2(130, 38); b_apply.pressed.connect(_close_options.bind(true))
	bot.add_child(b_cancel); bot.add_child(b_apply)
	main_v.add_child(bot)


func _build_modals() -> void:
	_shop_panel = _make_modal_panel("GOBLIN MERCHANT")
	_shop_panel.theme = _ui_theme
	_shop_panel.offset_left = -210; _shop_panel.offset_right = 210; _shop_panel.offset_top = -170; _shop_panel.offset_bottom = 170
	var s_box := _shop_panel.get_node("Margin/VBox") as VBoxContainer
	_shop_gold_lbl = Label.new(); _shop_gold_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; s_box.add_child(_shop_gold_lbl)
	_shop_btn_dmg = Button.new(); _shop_btn_dmg.text = "Sharpen Blade (+8 Dmg) [Lv.0/5] - 40G"; _shop_btn_dmg.pressed.connect(_buy.bind(40, "damage"))
	_shop_btn_armor = Button.new(); _shop_btn_armor.text = "Iron Armor (+30 HP) [Lv.0/5] - 50G"; _shop_btn_armor.pressed.connect(_buy.bind(50, "armor"))
	_shop_btn_stamina = Button.new(); _shop_btn_stamina.text = "Quick Stamina (+30 Stam) [Lv.0/5] - 35G"; _shop_btn_stamina.pressed.connect(_buy.bind(35, "stamina"))
	var b_close := Button.new(); b_close.text = "Close [Esc]"; b_close.pressed.connect(_close_shop)
	s_box.add_child(_shop_btn_dmg); s_box.add_child(_shop_btn_armor); s_box.add_child(_shop_btn_stamina); s_box.add_child(b_close)
	add_child(_shop_panel)

	_pause_panel = _make_modal_panel("PAUSED")
	_pause_panel.theme = _ui_theme
	_pause_panel.offset_top = -235; _pause_panel.offset_bottom = 235
	var p_sb := StyleBoxFlat.new()
	p_sb.bg_color = Color(0.06, 0.05, 0.07, 0.94)
	p_sb.border_color = Color(0.76, 0.58, 0.24)
	p_sb.set_border_width_all(2)
	p_sb.set_corner_radius_all(8)
	_pause_panel.add_theme_stylebox_override("panel", p_sb)
	var p_box := _pause_panel.get_node("Margin/VBox") as VBoxContainer
	var res_btn := Button.new(); res_btn.text = "Resume"; res_btn.pressed.connect(_on_resume_pressed)
	var ret_btn := Button.new(); ret_btn.text = "Return to Spawn"; ret_btn.pressed.connect(_on_return_to_spawn_pressed)
	var save_btn := Button.new(); save_btn.text = "Save Game"; save_btn.pressed.connect(func() -> void:
		if _controller and _controller.has_method("save_game"):
			_controller.save_game()
		_toggle_pause()
	)
	_mute_btn = Button.new(); _mute_btn.text = "Music: ON"; _mute_btn.pressed.connect(_on_mute_pressed)
	var pset_btn := Button.new(); pset_btn.text = "Options"; pset_btn.pressed.connect(_open_options.bind("pause"))
	var rst_btn := Button.new(); rst_btn.text = "Save & Main Menu"; rst_btn.pressed.connect(func() -> void:
		if _controller and _controller.has_method("save_game"):
			_controller.save_game()
		_on_restart_pressed()
	)
	var quit_btn := Button.new(); quit_btn.text = "Save & Quit"; quit_btn.pressed.connect(func() -> void:
		if _controller and _controller.has_method("save_game"):
			_controller.save_game()
		get_tree().quit()
	)
	p_box.add_child(res_btn); p_box.add_child(ret_btn); p_box.add_child(save_btn); p_box.add_child(_mute_btn); p_box.add_child(pset_btn); p_box.add_child(rst_btn); p_box.add_child(quit_btn)
	add_child(_pause_panel)

	_build_slot_picker_panel()
	_build_stats_panel()

	_death_panel = _make_modal_panel("THIS IS HOW YOU DIED")
	_death_panel.theme = _ui_theme
	var d_box := _death_panel.get_node("Margin/VBox") as VBoxContainer
	var rsp_btn := Button.new(); rsp_btn.text = "Respawn in Courtyard"; rsp_btn.pressed.connect(_on_respawn_pressed)
	d_box.add_child(rsp_btn)
	add_child(_death_panel)

	_victory_panel = _make_modal_panel("VICTORY!")
	_victory_panel.theme = _ui_theme
	_victory_panel.offset_left = -210; _victory_panel.offset_right = 210; _victory_panel.offset_top = -145; _victory_panel.offset_bottom = 145
	var v_box := _victory_panel.get_node("Margin/VBox") as VBoxContainer
	_victory_label = Label.new(); _victory_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var cont_btn := Button.new(); cont_btn.text = "Keep Exploring"; cont_btn.pressed.connect(_on_continue_pressed)
	var vrst_btn := Button.new(); vrst_btn.text = "Main Menu"; vrst_btn.pressed.connect(_on_restart_pressed)
	v_box.add_child(_victory_label); v_box.add_child(cont_btn); v_box.add_child(vrst_btn)
	add_child(_victory_panel)

	# NPC Dialogue Panel (Hogwarts Legacy style)
	_dialogue_panel = _make_modal_panel("NPC")
	_dialogue_panel.theme = _ui_theme
	_dialogue_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_dialogue_panel.offset_left = -320; _dialogue_panel.offset_right = 320
	_dialogue_panel.offset_top = -250; _dialogue_panel.offset_bottom = -95
	var dlg_box := _dialogue_panel.get_node("Margin/VBox") as VBoxContainer
	_dialogue_speaker_lbl = dlg_box.get_child(0) as Label
	_dialogue_speaker_lbl.modulate = Color(0.95, 0.78, 0.30)
	_dialogue_body_lbl = Label.new()
	_dialogue_body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dialogue_body_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var dlg_ok := Button.new(); dlg_ok.text = "Continue [Esc / Click]"; dlg_ok.pressed.connect(_close_dialogue)
	dlg_box.add_child(_dialogue_body_lbl); dlg_box.add_child(dlg_ok)
	add_child(_dialogue_panel)


func _add_slider(parent: Control, label_txt: String, min_v: float, max_v: float, val: float) -> HSlider:
	var lbl := Label.new(); lbl.text = label_txt; parent.add_child(lbl)
	var sl := HSlider.new(); sl.min_value = min_v; sl.max_value = max_v; sl.step = 0.02; sl.value = val
	parent.add_child(sl)
	return sl


func _make_bar(col: Color, width: float) -> ProgressBar:
	var bar := ProgressBar.new(); bar.custom_minimum_size = Vector2(width, 22); bar.show_percentage = false
	var sb := StyleBoxFlat.new(); sb.bg_color = col; bar.add_theme_stylebox_override("fill", sb)
	return bar


func _center_label(lbl: Label) -> Label:
	lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 13)
	return lbl


func _pad(ctrl: Control, px: int) -> MarginContainer:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", px); m.add_theme_constant_override("margin_top", px)
	m.add_theme_constant_override("margin_right", px); m.add_theme_constant_override("margin_bottom", px)
	m.add_child(ctrl)
	return m


func _make_modal_panel(title_txt: String) -> PanelContainer:
	var p := PanelContainer.new(); p.set_anchors_preset(Control.PRESET_CENTER)
	p.offset_left = -160; p.offset_top = -120; p.offset_right = 160; p.offset_bottom = 120; p.visible = false
	var m := MarginContainer.new(); m.name = "Margin"
	m.add_theme_constant_override("margin_left", 20); m.add_theme_constant_override("margin_top", 20)
	m.add_theme_constant_override("margin_right", 20); m.add_theme_constant_override("margin_bottom", 20)
	p.add_child(m)
	var v := VBoxContainer.new(); v.name = "VBox"; v.add_theme_constant_override("separation", 10); m.add_child(v)
	var t := Label.new(); t.text = title_txt; t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_size_override("font_size", 22); v.add_child(t)
	return p


func _build_slot_picker_panel() -> void:
	_slot_panel = _make_modal_panel("SELECT SAVE SLOT")
	_slot_panel.theme = _ui_theme
	_slot_panel.offset_left = -265; _slot_panel.offset_right = 265
	_slot_panel.offset_top = -175; _slot_panel.offset_bottom = 175
	var s_box := _slot_panel.get_node("Margin/VBox") as VBoxContainer
	_slot_title_lbl = s_box.get_child(0) as Label
	_slot_buttons.clear()
	_slot_del_buttons.clear()
	for s: int in range(1, 4):
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(380, 48)
		btn.pressed.connect(_on_slot_chosen.bind(s))
		row.add_child(btn)
		_slot_buttons.append(btn)

		var del_btn := Button.new()
		del_btn.text = "Delete"
		del_btn.custom_minimum_size = Vector2(76, 48)
		del_btn.add_theme_color_override("font_color", Color(0.95, 0.35, 0.32))
		del_btn.pressed.connect(_on_slot_deleted.bind(s))
		row.add_child(del_btn)
		_slot_del_buttons.append(del_btn)

		s_box.add_child(row)
	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.pressed.connect(func() -> void:
		_slot_panel.visible = false
		if _slot_mode == "load":
			_home_root.visible = true
		elif _slot_mode == "new":
			_diff_root.visible = true
		else:
			_pause_panel.visible = true
	)
	s_box.add_child(cancel_btn)
	add_child(_slot_panel)


func _on_slot_deleted(slot_idx: int) -> void:
	if _pending_delete_slot != slot_idx:
		_pending_delete_slot = slot_idx
		for i: int in range(_slot_del_buttons.size()):
			_slot_del_buttons[i].text = "Sure?" if (i + 1) == slot_idx else "Delete"
		return
	_pending_delete_slot = -1
	if _controller and _controller.has_method("delete_slot"):
		_controller.delete_slot(slot_idx)
	if _continue_btn and _controller and _controller.has_method("has_save_file"):
		_continue_btn.visible = _controller.has_save_file()
	_open_slot_picker(_slot_mode)


func _open_slot_picker(mode: String) -> void:
	_pending_delete_slot = -1
	for b: Button in _slot_del_buttons:
		if is_instance_valid(b):
			b.text = "Delete"
	_slot_mode = mode
	if mode == "load":
		_home_root.visible = false
		_slot_title_lbl.text = "LOAD SAVED GAME"
	elif mode == "new":
		_diff_root.visible = false
		_slot_title_lbl.text = "CHOOSE SLOT FOR NEW GAME"
	elif mode == "save_menu":
		_pause_panel.visible = false
		_slot_title_lbl.text = "SAVE & RETURN TO MENU"
	elif mode == "save_quit":
		_pause_panel.visible = false
		_slot_title_lbl.text = "SAVE & QUIT GAME"
	else:
		_pause_panel.visible = false
		_slot_title_lbl.text = "SAVE TO SLOT"

	for i: int in range(3):
		var slot_idx := i + 1
		var btn := _slot_buttons[i]
		var del_btn := _slot_del_buttons[i]
		var info := {"exists": false}
		if _controller and _controller.has_method("get_slot_summary"):
			info = _controller.get_slot_summary(slot_idx)
		if bool(info.get("exists", false)):
			var pt := float(info.get("play_time", 0.0))
			var mins := int(floor(pt / 60.0))
			var secs := int(pt) % 60
			var boss_tag := " [BOSS SLAIN]" if bool(info.get("boss_killed", false)) else ""
			btn.text = "Slot %d  |  Gold: %d  |  Kills: %d  |  %02d:%02d%s" % [
				slot_idx, int(info.get("gold", 0)), int(info.get("guards_killed", 0)), mins, secs, boss_tag
			]
			btn.disabled = false
			del_btn.disabled = false
			del_btn.visible = true
		else:
			btn.text = "Slot %d  —  [Empty]" % slot_idx
			btn.disabled = (mode == "load")
			del_btn.disabled = true
			del_btn.visible = false
	_slot_panel.visible = true
	_focus_first_button(_slot_panel)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _on_slot_chosen(slot_idx: int) -> void:
	_selected_slot = slot_idx
	_slot_panel.visible = false
	if _slot_mode == "load":
		_start_loading_screen(true)
		return
	if _slot_mode == "new":
		_start_loading_screen(false)
		return
	if _controller and _controller.has_method("save_game"):
		_controller.save_game(slot_idx)
	if _slot_mode == "save_menu":
		_on_restart_pressed()
	elif _slot_mode == "save_quit":
		get_tree().quit()
	else:
		_pause_panel.visible = true


func _build_stats_panel() -> void:
	_stats_panel = _make_modal_panel("CHARACTER STATS & UPGRADES")
	_stats_panel.theme = _ui_theme
	_stats_panel.offset_left = -220; _stats_panel.offset_right = 220
	_stats_panel.offset_top = -190; _stats_panel.offset_bottom = 190
	var box := _stats_panel.get_node("Margin/VBox") as VBoxContainer
	_stats_body_lbl = Label.new()
	_stats_body_lbl.add_theme_font_size_override("font_size", 16)
	_stats_body_lbl.add_theme_color_override("font_color", Color(0.92, 0.88, 0.78))
	box.add_child(_stats_body_lbl)
	var close_btn := Button.new()
	close_btn.text = "Close [C / Esc]"
	close_btn.pressed.connect(_toggle_stats_panel)
	box.add_child(close_btn)
	add_child(_stats_panel)


func _toggle_stats_panel() -> void:
	if not _stats_panel:
		return
	var should_show := not _stats_panel.visible
	_stats_panel.visible = should_show
	get_tree().paused = should_show
	if should_show and _player:
		var bonus_dmg := float(_player.get("bonus_damage"))
		var m_hp := float(_player.get("max_hp"))
		var cur_hp := float(_player.get("hp"))
		var m_stm := float(_player.get("max_stamina"))
		var cur_stm := float(_player.get("stamina"))
		var stm_reg := float(_player.get("stamina_regen"))
		var gld := int(_player.get("gold"))
		var lvl := int(_player.get("level"))
		var cur_xp := int(_player.get("xp"))
		var dmg_lv := int(_player.get("shop_dmg_lv"))
		var arm_lv := int(_player.get("shop_armor_lv"))
		var stm_lv := int(_player.get("shop_stamina_lv"))
		var cleave_dmg := 28.0 + bonus_dmg
		var whirl_dmg := 42.0 + bonus_dmg * 1.2
		_stats_body_lbl.text = (
			"Level:  %d / 10   (XP: %d)\n" +
			"Health:  %d / %d\n" +
			"Stamina:  %d / %d  (Regen: %.1f/s)\n" +
			"Bonus Damage:  +%.0f\n" +
			"Cleave: %.0f dmg   |   Whirlwind: %.0f dmg\n" +
			"Gold:  %d   |   Difficulty: %s\n\n" +
			"--- SHOP UPGRADES (MAX Lv.5) ---\n" +
			"Sharpened Blade:  Lv. %d / 5  (+%d dmg)\n" +
			"Reinforced Armor:  Lv. %d / 5  (+%d HP)\n" +
			"Endurance Training:  Lv. %d / 5  (+%d Stamina)"
		) % [
			lvl, cur_xp,
			int(ceil(cur_hp)), int(m_hp),
			int(cur_stm), int(m_stm), stm_reg,
			bonus_dmg, cleave_dmg, whirl_dmg,
			gld, str(_player.get("difficulty")).capitalize(),
			dmg_lv, dmg_lv * 8,
			arm_lv, arm_lv * 30,
			stm_lv, stm_lv * 30
		]
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	else:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
