extends Control
class_name MinimapHUD

## AAA Dark-Fantasy Compass Bar + Circular Hillshaded Terrain Radar + [M] Kingdom Map.

const MAP_SIZE := 440.0
const TEX_RES := 320
const RADAR_SIZE := 176.0
const RADAR_WORLD_RADIUS := 95.0

const POIS := [
	{"name": "Village", "pos": Vector2(0.0, 150.0), "color": Color(0.38, 0.90, 0.48), "kind": "village"},
	{"name": "Grand Citadel", "pos": Vector2(0.0, -76.0), "color": Color(0.96, 0.25, 0.20), "kind": "boss"},
	{"name": "South Outpost", "pos": Vector2(-18.0, 92.0), "color": Color(0.96, 0.56, 0.16), "kind": "camp"},
	{"name": "Crossroads Watch", "pos": Vector2(28.0, 56.0), "color": Color(0.78, 0.64, 0.94), "kind": "fort"},
	{"name": "East Camp", "pos": Vector2(96.0, 38.0), "color": Color(0.96, 0.56, 0.16), "kind": "camp"},
	{"name": "SE Camp", "pos": Vector2(92.0, 128.0), "color": Color(0.96, 0.56, 0.16), "kind": "camp"},
	{"name": "NE Camp", "pos": Vector2(105.0, -68.0), "color": Color(0.96, 0.56, 0.16), "kind": "camp"},
	{"name": "West Hamlet", "pos": Vector2(-88.0, 82.0), "color": Color(0.50, 0.80, 0.96), "kind": "hamlet"},
	{"name": "SW Hamlet", "pos": Vector2(-95.0, 145.0), "color": Color(0.50, 0.80, 0.96), "kind": "hamlet"},
	{"name": "Sunken Ruins", "pos": Vector2(-120.0, 18.0), "color": Color(0.68, 0.38, 0.95), "kind": "crypt"},
	{"name": "West Fort", "pos": Vector2(-92.0, -24.0), "color": Color(0.78, 0.64, 0.94), "kind": "fort"},
	{"name": "East Fort", "pos": Vector2(72.0, -14.0), "color": Color(0.78, 0.64, 0.94), "kind": "fort"},
	{"name": "Crypt", "pos": Vector2(-46.0, -52.0), "color": Color(0.68, 0.38, 0.95), "kind": "crypt"},
	{"name": "Shadow Shrine", "pos": Vector2(62.0, -128.0), "color": Color(0.68, 0.38, 0.95), "kind": "crypt"},
	{"name": "Bloodstone Bastion", "pos": Vector2(-115.0, -110.0), "color": Color(0.78, 0.64, 0.94), "kind": "fort"},
]

const CARDINALS := [
	{"label": "N", "angle": 0.0, "col": Color(0.98, 0.38, 0.28)},
	{"label": "NE", "angle": PI * 0.25, "col": Color(0.82, 0.78, 0.68)},
	{"label": "E", "angle": PI * 0.5, "col": Color(0.95, 0.88, 0.72)},
	{"label": "SE", "angle": PI * 0.75, "col": Color(0.82, 0.78, 0.68)},
	{"label": "S", "angle": PI, "col": Color(0.95, 0.88, 0.72)},
	{"label": "SW", "angle": -PI * 0.75, "col": Color(0.82, 0.78, 0.68)},
	{"label": "W", "angle": -PI * 0.5, "col": Color(0.95, 0.88, 0.72)},
	{"label": "NW", "angle": -PI * 0.25, "col": Color(0.82, 0.78, 0.68)},
]

var _player: Node3D
var _full_map_open: bool = false
var _redraw_timer: float = 0.0
var _pulse_t: float = 0.0
var _terrain_tex: ImageTexture = null
var _radar_clip: Panel
var _radar_tex_rect: TextureRect


func _ready() -> void:
	_build_radar_clip()
	_generate_terrain_texture()


func _build_radar_clip() -> void:
	_radar_clip = Panel.new()
	_radar_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_radar_clip.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	_radar_clip.show_behind_parent = true
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 1)
	sb.set_corner_radius_all(int(RADAR_SIZE))
	_radar_clip.add_theme_stylebox_override("panel", sb)
	_radar_clip.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_radar_clip.offset_left = -RADAR_SIZE - 18.0
	_radar_clip.offset_top = -RADAR_SIZE - 18.0
	_radar_clip.offset_right = -18.0
	_radar_clip.offset_bottom = -18.0
	add_child(_radar_clip)

	_radar_tex_rect = TextureRect.new()
	_radar_tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_radar_tex_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_radar_clip.add_child(_radar_tex_rect)


func _generate_terrain_texture() -> void:
	var wg := get_tree().root.find_child("WorldGenerator", true, false)
	var img := Image.create(TEX_RES, TEX_RES, false, Image.FORMAT_RGBA8)
	var half := MAP_SIZE * 0.5

	for py: int in range(TEX_RES):
		var wz := -half + (float(py) / float(TEX_RES - 1)) * MAP_SIZE
		for px: int in range(TEX_RES):
			var wx := -half + (float(px) / float(TEX_RES - 1)) * MAP_SIZE
			var h := 1.0
			var hx := 1.0
			var hz := 1.0
			if wg and wg.has_method("get_height_at"):
				h = float(wg.get_height_at(wx, wz))
				hx = float(wg.get_height_at(wx + 1.5, wz))
				hz = float(wg.get_height_at(wx, wz + 1.5))

			# Hillshade normal
			var n := Vector3(h - hx, 1.8, h - hz).normalized()
			var shade := clampf(n.dot(Vector3(0.45, 0.78, 0.42)) * 0.85 + 0.35, 0.45, 1.25)

			var col := Color(0.11, 0.19, 0.10) # dark forest grass
			if h > 6.5:
				col = Color(0.24, 0.22, 0.20) # citadel stone plateau
			elif h > 3.2:
				col = Color(0.18, 0.22, 0.14) # highlands

			# Winding river
			var river_z := 14.0 + sin(wx * 0.05) * 6.0
			if absf(wz - river_z) < 4.2:
				col = Color(0.09, 0.28, 0.44)
			elif absf(wz - river_z) < 6.0:
				col = Color(0.18, 0.20, 0.15)

			# Roads & Village Plaza
			var p2 := Vector2(wx, wz)
			if p2.distance_to(Vector2(0.0, 150.0)) < 15.0:
				col = Color(0.28, 0.25, 0.21)
			elif _dist_seg(p2, Vector2(0.0, 150.0), Vector2(0.0, -42.0)) < 3.5 or _dist_seg(p2, Vector2(0.0, 150.0), Vector2(96.0, 38.0)) < 3.0:
				col = Color(0.26, 0.20, 0.14)

			# Grand Citadel walls & courtyard
			if absf(wx) <= 23.0 and wz <= -41.0 and wz >= -113.0:
				col = Color(0.22, 0.20, 0.21)
				if absf(absf(wx) - 22.0) < 2.2 or absf(wz + 42.0) < 2.2 or absf(wz + 78.0) < 2.2 or absf(wz + 112.0) < 2.2:
					col = Color(0.45, 0.40, 0.36)

			col = Color(col.r * shade, col.g * shade, col.b * shade, 1.0)
			img.set_pixel(px, py, col)

	_terrain_tex = ImageTexture.create_from_image(img)
	if _radar_tex_rect:
		_radar_tex_rect.texture = _terrain_tex


func _dist_seg(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var lsq := ab.length_squared()
	if lsq < 0.001:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / lsq, 0.0, 1.0)
	return p.distance_to(a + ab * t)


func bind_player(p: Node3D) -> void:
	_player = p
	if not _terrain_tex:
		_generate_terrain_texture()


func toggle_full_map() -> void:
	_full_map_open = not _full_map_open
	queue_redraw()


func _process(delta: float) -> void:
	if not visible or not is_instance_valid(_player):
		return
	_pulse_t += delta
	_redraw_timer += delta
	if _redraw_timer >= 0.04:
		_redraw_timer = 0.0
		_update_radar_texture_transform()
		queue_redraw()


func _get_zone_name(p_pos: Vector2) -> String:
	var best_name := "Whispering Wilderness"
	var best_d := 28.0
	for poi: Dictionary in POIS:
		var d := p_pos.distance_to(poi["pos"] as Vector2)
		if d < best_d:
			best_d = d
			best_name = str(poi["name"])
	if absf(p_pos.x) <= 26.0 and p_pos.y <= -38.0 and p_pos.y >= -116.0:
		return "Grand Citadel"
	if absf(p_pos.y - (14.0 + sin(p_pos.x * 0.05) * 6.0)) < 7.0:
		return "Silverflow River"
	return best_name


func _update_radar_texture_transform() -> void:
	if not _radar_tex_rect or not is_instance_valid(_player):
		return
	var px_per_m := (RADAR_SIZE * 0.5) / RADAR_WORLD_RADIUS
	var full_px := MAP_SIZE * px_per_m
	_radar_tex_rect.size = Vector2(full_px, full_px)
	var p_pos := Vector2(_player.global_position.x, _player.global_position.z)
	var norm := (p_pos + Vector2(MAP_SIZE * 0.5, MAP_SIZE * 0.5)) / MAP_SIZE
	_radar_tex_rect.position = Vector2(RADAR_SIZE * 0.5, RADAR_SIZE * 0.5) - norm * full_px


func _get_heading_rad() -> float:
	var cam := get_viewport().get_camera_3d()
	if cam:
		var fwd := -cam.global_transform.basis.z
		return atan2(fwd.x, -fwd.z)
	if is_instance_valid(_player):
		var fwd_p := _player.global_transform.basis.z
		return atan2(fwd_p.x, -fwd_p.z)
	return 0.0


func _draw() -> void:
	if not is_instance_valid(_player):
		return
	var p_pos := Vector2(_player.global_position.x, _player.global_position.z)
	var heading := _get_heading_rad()
	var font := ThemeDB.fallback_font
	var vp_size := get_viewport_rect().size

	_draw_compass(vp_size, p_pos, heading, font)
	_draw_radar_overlay(vp_size, p_pos, heading, font)
	if _full_map_open:
		_draw_full_map(vp_size, p_pos, heading, font)


func _draw_compass(vp_size: Vector2, p_pos: Vector2, heading: float, font: Font) -> void:
	var w := 460.0
	var h := 40.0
	var x0 := (vp_size.x - w) * 0.5
	var y0 := 12.0
	var cx := x0 + w * 0.5
	var cy := y0 + h * 0.5
	var fov_span := PI * 0.62

	# Tapered dark-fantasy bar
	var poly := PackedVector2Array([
		Vector2(x0 + 18.0, y0), Vector2(x0 + w - 18.0, y0),
		Vector2(x0 + w, cy), Vector2(x0 + w - 18.0, y0 + h),
		Vector2(x0 + 18.0, y0 + h), Vector2(x0, cy)
	])
	draw_colored_polygon(poly, Color(0.04, 0.03, 0.06, 0.86))
	draw_polyline(poly + PackedVector2Array([poly[0]]), Color(0.68, 0.52, 0.22, 0.92), 1.6)

	# Degree tick marks every 15 deg
	for deg: int in range(0, 360, 15):
		var rel := wrapf(deg_to_rad(float(deg)) - heading, -PI, PI)
		if absf(rel) <= fov_span:
			var tx := cx + (rel / fov_span) * (w * 0.44)
			var tick_h := 6.0 if deg % 45 == 0 else 3.5
			draw_line(Vector2(tx, y0 + 2.0), Vector2(tx, y0 + 2.0 + tick_h), Color(0.55, 0.48, 0.36, 0.65), 1.0)

	# Center pointer
	draw_colored_polygon(PackedVector2Array([
		Vector2(cx - 5.0, y0 - 1.0), Vector2(cx + 5.0, y0 - 1.0), Vector2(cx, y0 + 6.0)
	]), Color(0.96, 0.78, 0.26))

	for c: Dictionary in CARDINALS:
		var rel := wrapf(float(c["angle"]) - heading, -PI, PI)
		if absf(rel) <= fov_span:
			var px := cx + (rel / fov_span) * (w * 0.44)
			var lbl: String = c["label"]
			var fsz := 15 if lbl.length() == 1 else 12
			draw_string(font, Vector2(px - float(lbl.length()) * 4.5, cy + 4.0), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, c["col"])

	# POI markers + distance to Boss
	for poi: Dictionary in POIS:
		var d: Vector2 = (poi["pos"] as Vector2) - p_pos
		var ang := atan2(d.x, -d.y)
		var rel := wrapf(ang - heading, -PI, PI)
		if absf(rel) <= fov_span:
			var px := cx + (rel / fov_span) * (w * 0.44)
			var py := y0 + h - 8.0
			_draw_poi_icon(Vector2(px, py), str(poi["kind"]), poi["color"], 4.5)
			if str(poi["kind"]) == "boss":
				var dist_str := "%dm" % int(round(d.length()))
				draw_string(font, Vector2(px - 12.0, y0 + h + 13.0), dist_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.98, 0.45, 0.38))


func _draw_radar_overlay(vp_size: Vector2, p_pos: Vector2, heading: float, font: Font) -> void:
	var r := RADAR_SIZE * 0.5
	var center := Vector2(vp_size.x - r - 18.0, vp_size.y - r - 18.0)
	var scale_f := r / RADAR_WORLD_RADIUS

	# Concentric range rings & FOV vision cone
	draw_arc(center, r * 0.5, 0.0, TAU, 40, Color(0.85, 0.72, 0.42, 0.14), 1.0, true)
	draw_line(center + Vector2(-r, 0), center + Vector2(r, 0), Color(0.85, 0.72, 0.42, 0.10), 1.0)
	draw_line(center + Vector2(0, -r), center + Vector2(0, r), Color(0.85, 0.72, 0.42, 0.10), 1.0)
	_draw_fov_cone(center, heading, r * 0.68)

	# Entities inside circular clip
	for e: Node in get_tree().get_nodes_in_group("enemies"):
		if e is Node3D and not e.get("is_final_boss"):
			var ep := Vector2((e as Node3D).global_position.x, (e as Node3D).global_position.z)
			var pt := center + (ep - p_pos) * scale_f
			if pt.distance_to(center) <= r - 6.0:
				draw_circle(pt, 3.2, Color(0.05, 0.02, 0.02))
				draw_circle(pt, 2.2, Color(0.96, 0.24, 0.20))

	for obj: Node in get_tree().get_nodes_in_group("interactables"):
		if obj is Node3D and obj.get("opened") != true:
			var k := str(obj.get("kind"))
			var op := Vector2((obj as Node3D).global_position.x, (obj as Node3D).global_position.z)
			var pt := center + (op - p_pos) * scale_f
			if pt.distance_to(center) <= r - 6.0:
				if k == "chest" or k == "relic":
					var col := Color(0.32, 0.90, 1.0) if k == "relic" else Color(0.96, 0.80, 0.22)
					draw_rect(Rect2(pt - Vector2(2.5, 2.5), Vector2(5, 5)), col, true)
				elif k == "merchant" or k == "npc":
					var col := Color(0.98, 0.86, 0.24) if k == "npc" else Color(0.35, 0.92, 0.52)
					draw_circle(pt, 3.2, Color(0.06, 0.04, 0.02))
					draw_circle(pt, 2.2, col)

	for poi: Dictionary in POIS:
		var pt := center + ((poi["pos"] as Vector2) - p_pos) * scale_f
		var clamped := center + (pt - center).limit_length(r - 8.0)
		if str(poi["kind"]) == "boss":
			var pulse_r := 7.0 + sin(_pulse_t * 4.0) * 2.5
			draw_arc(clamped, pulse_r, 0.0, TAU, 24, Color(0.98, 0.25, 0.18, 0.65), 1.6, true)
		_draw_poi_icon(clamped, str(poi["kind"]), poi["color"], 5.0)

	_draw_player_arrow(center, heading, 8.5)

	# WoW-style layered Bronze/Gold Bezel + N/E/S/W badges + Zone & Coords Pills
	draw_arc(center, r, 0.0, TAU, 64, Color(0.12, 0.09, 0.06, 0.96), 6.0, true)
	draw_arc(center, r + 2.0, 0.0, TAU, 64, Color(0.82, 0.62, 0.24, 0.98), 2.5, true)
	draw_arc(center, r - 2.5, 0.0, TAU, 64, Color(0.42, 0.30, 0.12, 0.90), 1.2, true)
	for card_idx: int in range(4):
		var ang := float(card_idx) * PI * 0.5
		var c_pos := center + Vector2(sin(ang), -cos(ang)) * r
		var c_lbl: String = ["N", "E", "S", "W"][card_idx]
		var c_col := Color(0.98, 0.38, 0.28) if card_idx == 0 else Color(0.92, 0.84, 0.64)
		draw_circle(c_pos, 9.0, Color(0.08, 0.06, 0.09, 0.96))
		draw_arc(c_pos, 9.0, 0.0, TAU, 20, Color(0.82, 0.62, 0.24), 1.6, true)
		draw_string(font, c_pos + Vector2(-4.2, 4.0), c_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, c_col)

	var z_name := _get_zone_name(p_pos).to_upper()
	var z_rect := Rect2(center.x - r, center.y - r - 32.0, RADAR_SIZE, 22.0)
	draw_rect(z_rect, Color(0.05, 0.04, 0.07, 0.88), true)
	draw_rect(z_rect, Color(0.76, 0.58, 0.22, 0.85), false, 1.3)
	draw_string(font, Vector2(z_rect.position.x + 8.0, z_rect.position.y + 15.0), z_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.96, 0.84, 0.52))
	draw_string(font, center + Vector2(-62.0, r + 16.0), "X:%d Z:%d  |  [M] Map" % [int(round(p_pos.x)), int(round(p_pos.y))], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.90, 0.84, 0.68))


func _draw_fov_cone(center: Vector2, heading: float, radius: float) -> void:
	var half_fov := deg_to_rad(32.0)
	var pts := PackedVector2Array([center])
	for i: int in range(9):
		var a := heading - half_fov + (float(i) / 8.0) * (half_fov * 2.0)
		pts.append(center + Vector2(sin(a), -cos(a)) * radius)
	draw_colored_polygon(pts, Color(1.0, 0.90, 0.45, 0.14))


func _draw_full_map(vp_size: Vector2, p_pos: Vector2, heading: float, font: Font) -> void:
	var sz := minf(vp_size.x, vp_size.y) * 0.78
	var rect := Rect2((vp_size.x - sz) * 0.5, (vp_size.y - sz) * 0.5, sz, sz)
	var center := rect.position + Vector2(sz, sz) * 0.5
	var scale_f := sz / MAP_SIZE

	draw_rect(Rect2(Vector2.ZERO, vp_size), Color(0.0, 0.0, 0.0, 0.65), true)
	if _terrain_tex:
		draw_texture_rect(_terrain_tex, rect, false)
	else:
		draw_rect(rect, Color(0.06, 0.05, 0.08, 0.96), true)

	# Subtle tactical grid
	for g: int in range(1, 4):
		var gx := rect.position.x + sz * (float(g) / 4.0)
		var gy := rect.position.y + sz * (float(g) / 4.0)
		draw_line(Vector2(gx, rect.position.y), Vector2(gx, rect.position.y + sz), Color(0.8, 0.7, 0.4, 0.12), 1.0)
		draw_line(Vector2(rect.position.x, gy), Vector2(rect.position.x + sz, gy), Color(0.8, 0.7, 0.4, 0.12), 1.0)

	for poi: Dictionary in POIS:
		var pt := center + (poi["pos"] as Vector2) * scale_f
		if str(poi["kind"]) == "boss":
			var pulse_r := 11.0 + sin(_pulse_t * 4.0) * 3.0
			draw_arc(pt, pulse_r, 0.0, TAU, 28, Color(0.98, 0.25, 0.18, 0.7), 2.0, true)
		_draw_poi_icon(pt, str(poi["kind"]), poi["color"], 7.5)
		var pname: String = poi["name"]
		draw_string(font, pt + Vector2(11.0, 5.0), pname, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.04, 0.03, 0.05))
		draw_string(font, pt + Vector2(10.0, 4.0), pname, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.96, 0.92, 0.82))

	_draw_fov_cone(center + p_pos * scale_f, heading, 34.0)
	_draw_player_arrow(center + p_pos * scale_f, heading, 10.5)
	draw_rect(rect, Color(0.82, 0.62, 0.24, 1.0), false, 3.0)
	draw_rect(Rect2(rect.position.x, rect.position.y, sz, 36.0), Color(0.04, 0.03, 0.06, 0.88), true)
	draw_string(font, Vector2(rect.position.x + 14.0, rect.position.y + 24.0), "KINGDOM OF ASHES  —  %s  (X:%d Z:%d)  [M] Close" % [_get_zone_name(p_pos), int(round(p_pos.x)), int(round(p_pos.y))], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.96, 0.78, 0.30))

	# Map Legend Box (bottom-left of Full Map)
	var leg_rect := Rect2(rect.position.x + 10.0, rect.position.y + sz - 106.0, 148.0, 96.0)
	draw_rect(leg_rect, Color(0.04, 0.03, 0.06, 0.88), true)
	draw_rect(leg_rect, Color(0.64, 0.48, 0.20, 0.85), false, 1.2)
	var leg_items := [
		["Boss Citadel", "boss", Color(0.96, 0.25, 0.20)],
		["Safe Village", "village", Color(0.38, 0.90, 0.48)],
		["Raider Camp", "camp", Color(0.96, 0.56, 0.16)],
		["Fort / Crypt", "fort", Color(0.78, 0.64, 0.94)],
	]
	for li: int in range(leg_items.size()):
		var iy := leg_rect.position.y + 18.0 + float(li) * 21.0
		_draw_poi_icon(Vector2(leg_rect.position.x + 16.0, iy - 4.0), str(leg_items[li][1]), leg_items[li][2], 5.0)
		draw_string(font, Vector2(leg_rect.position.x + 28.0, iy), str(leg_items[li][0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.90, 0.86, 0.76))


func _draw_poi_icon(pt: Vector2, kind: String, col: Color, sz: float) -> void:
	if kind == "boss":
		var pts := PackedVector2Array([
			pt + Vector2(0, -sz * 1.25), pt + Vector2(sz * 1.1, 0),
			pt + Vector2(0, sz * 1.25), pt + Vector2(-sz * 1.1, 0)
		])
		draw_colored_polygon(pts, col)
		draw_polyline(pts + PackedVector2Array([pts[0]]), Color(0.1, 0.02, 0.02), 1.5)
	elif kind == "village":
		var pts := PackedVector2Array([
			pt + Vector2(0, -sz), pt + Vector2(sz, 0),
			pt + Vector2(sz * 0.7, sz), pt + Vector2(-sz * 0.7, sz), pt + Vector2(-sz, 0)
		])
		draw_colored_polygon(pts, col)
	elif kind == "camp":
		var pts := PackedVector2Array([
			pt + Vector2(0, -sz), pt + Vector2(sz, sz * 0.85), pt + Vector2(-sz, sz * 0.85)
		])
		draw_colored_polygon(pts, col)
	else:
		draw_circle(pt, sz * 0.85, Color(0.05, 0.05, 0.06))
		draw_circle(pt, sz * 0.65, col)


func _draw_player_arrow(center: Vector2, heading: float, sz: float) -> void:
	var dir := Vector2(sin(heading), -cos(heading))
	var perp := Vector2(-dir.y, dir.x)
	var pts := PackedVector2Array([
		center + dir * sz,
		center - dir * (sz * 0.65) + perp * (sz * 0.72),
		center - dir * (sz * 0.2),
		center - dir * (sz * 0.65) - perp * (sz * 0.72),
	])
	draw_colored_polygon(pts, Color(1.0, 0.92, 0.32))
	draw_polyline(pts + PackedVector2Array([pts[0]]), Color(0.08, 0.05, 0.02), 1.4)
