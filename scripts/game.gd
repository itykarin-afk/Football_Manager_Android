extends Node3D

const SAVE_PATH := "user://football_manager_save.json"

var rng := RandomNumberGenerator.new()
var team_name := ""
var coins := 1200
var team_strength := 62
var match_minute := 0
var home_score := 0
var away_score := 0
var match_running := false
var match_elapsed := 0.0
var players: Array[Node3D] = []
var player_velocities: Array[Vector3] = []
var ball: MeshInstance3D
var camera_3d: Camera3D
var ui: CanvasLayer
var screen_root: Control
var info_label: Label
var match_label: Label
var menu_panel: PanelContainer
var start_panel: PanelContainer
var match_timer: Timer

func _ready() -> void:
	rng.randomize()
	_load_save()
	_build_world()
	_build_ui()
	_show_home()

func _process(delta: float) -> void:
	if match_running:
		match_elapsed += delta
		if match_elapsed >= 2.0:
			match_elapsed = 0.0
			match_minute = min(match_minute + 1, 90)
			_simulate_match_step()
			_update_match_text()
			if match_minute >= 90:
				_finish_match()
		_move_players(delta)

func _build_world() -> void:
	var world_env := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.025, 0.045, 0.07)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.65, 0.72, 0.82)
	env.ambient_light_energy = 0.8
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -25, 0)
	sun.light_energy = 1.25
	add_child(sun)

	camera_3d = Camera3D.new()
	camera_3d.position = Vector3(0, 23, 25)
	camera_3d.rotation_degrees = Vector3(-42, 0, 0)
	camera_3d.current = true
	camera_3d.fov = 48
	add_child(camera_3d)

	_make_box("Pitch", Vector3(0, -0.25, 0), Vector3(18, 0.5, 30), Color(0.08, 0.38, 0.13))
	for i in range(10):
		var stripe_color = Color(0.09, 0.42, 0.15) if i % 2 == 0 else Color(0.07, 0.35, 0.12)
		_make_box("GrassStripe", Vector3(0, 0.015, -13.5 + i * 3), Vector3(17.8, 0.025, 3), stripe_color)

	_make_line_box(Vector3(0, 0.04, 0), Vector3(17.3, 0.035, 29.3), Color.WHITE)
	_make_line_box(Vector3(0, 0.05, 0), Vector3(17.3, 0.035, 0.035), Color.WHITE)
	_make_circle(Vector3(0, 0.06, 0), 2.8, Color.WHITE)
	_make_box("HalfLine", Vector3(0, 0.055, 0), Vector3(17.3, 0.025, 0.035), Color.WHITE)

	# Penalty boxes and goals
	for z in [-11.8, 11.8]:
		_make_line_box(Vector3(0, 0.06, z), Vector3(8.0, 0.025, 5.0), Color.WHITE)
		_make_box("GoalFrame", Vector3(0, 0.75, z + (1.0 if z < 0 else -1.0)), Vector3(3.2, 1.5, 0.12), Color(0.88, 0.9, 0.95))

	# Stylized stadium seating around the pitch
	for side in [-1, 1]:
		for tier in range(3):
			var stand := MeshInstance3D.new()
			var mesh := BoxMesh.new()
			mesh.size = Vector3(2.5, 1.0, 31.5)
			stand.mesh = mesh
			stand.position = Vector3(side * (10.2 + tier * 1.1), 0.4 + tier * 0.75, 0)
			var mat := StandardMaterial3D.new()
			mat.albedo_color = [Color(0.12,0.18,0.3), Color(0.16,0.23,0.36), Color(0.2,0.27,0.4)][tier]
			stand.material_override = mat
			add_child(stand)
	for end_z in [-16.8, 16.8]:
		for tier in range(2):
			var stand2 := MeshInstance3D.new()
			var mesh2 := BoxMesh.new()
			mesh2.size = Vector3(20.5, 0.8, 1.8)
			stand2.mesh = mesh2
			stand2.position = Vector3(0, 0.35 + tier * 0.65, end_z)
			var mat2 := StandardMaterial3D.new()
			mat2.albedo_color = Color(0.14 + tier * 0.04, 0.2, 0.32)
			stand2.material_override = mat2
			add_child(stand2)

	_create_ball()
	_create_players()

func _make_box(label: String, pos: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = label
	var mesh := BoxMesh.new()
	mesh.size = size
	node.mesh = mesh
	node.position = pos
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.95
	node.material_override = mat
	add_child(node)
	return node

func _make_line_box(pos: Vector3, size: Vector3, color: Color) -> void:
	_make_box("FieldMarking", pos, size, color)

func _make_circle(pos: Vector3, radius: float, color: Color) -> void:
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = radius - 0.035
	torus.outer_radius = radius
	ring.mesh = torus
	ring.position = pos
	ring.rotation_degrees.x = 90
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	ring.material_override = mat
	add_child(ring)

func _create_ball() -> void:
	ball = MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.22
	mesh.height = 0.44
	ball.mesh = mesh
	ball.position = Vector3(0, 0.25, 0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.95, 0.95, 0.88)
	ball.material_override = mat
	add_child(ball)

func _create_players() -> void:
	for i in range(22):
		var team_a := i < 11
		var idx := i if team_a else i - 11
		var x := float((idx % 4) - 1.5) * 2.5
		var z := (-7.0 + float(idx / 4) * 4.5) if team_a else (7.0 - float(idx / 4) * 4.5)
		if idx == 0:
			x = 0.0
			z = -12.2 if team_a else 12.2
		var player := _make_player(team_a, idx)
		player.position = Vector3(x, 0, z)
		players.append(player)
		player_velocities.append(Vector3.ZERO)

func _make_player(team_a: bool, idx: int) -> Node3D:
	var root := Node3D.new()
	root.name = ("Home_" if team_a else "Away_") + str(idx + 1)
	add_child(root)

	var body := MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.34
	capsule.height = 1.35
	body.mesh = capsule
	body.position.y = 0.85
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.05, 0.28, 0.9) if team_a else Color(0.9, 0.12, 0.08)
	body.material_override = mat
	root.add_child(body)

	var head := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.24
	sphere.height = 0.48
	head.mesh = sphere
	head.position.y = 1.65
	var skin := StandardMaterial3D.new()
	skin.albedo_color = Color(0.78, 0.57, 0.42)
	head.material_override = skin
	root.add_child(head)

	var leg_mat := StandardMaterial3D.new()
	leg_mat.albedo_color = Color(0.08, 0.08, 0.1)
	for side in [-1, 1]:
		var leg := MeshInstance3D.new()
		var leg_mesh := BoxMesh.new()
		leg_mesh.size = Vector3(0.16, 0.55, 0.18)
		leg.mesh = leg_mesh
		leg.position = Vector3(float(side) * 0.17, 0.28, 0)
		leg.material_override = leg_mat
		root.add_child(leg)
	return root

func _move_players(delta: float) -> void:
	for i in range(players.size()):
		var p := players[i]
		var is_home := i < 11
		var target := ball.position
		var idx := i if is_home else i - 11
		var home_x := float((idx % 4) - 1.5) * 2.5
		var home_z := (-7.0 + float(idx / 4) * 4.5) if is_home else (7.0 - float(idx / 4) * 4.5)
		if idx == 0:
			home_x = 0
			home_z = -12.2 if is_home else 12.2
		var formation_point := Vector3(home_x, 0, home_z)
		var chase := (i == (match_minute / 3) % 22) or p.position.distance_to(ball.position) < 3.0
		if chase:
			target = Vector3(ball.position.x * 0.65, 0, ball.position.z * 0.65)
		else:
			target = formation_point + Vector3(clampf(ball.position.x, -3.0, 3.0) * 0.18, 0, clampf(ball.position.z, -5.0, 5.0) * 0.18)
		var direction := target - p.position
		direction.y = 0
		if direction.length() > 0.12:
			p.position += direction.normalized() * min(2.4 * delta, direction.length())
			p.look_at(Vector3(target.x, p.position.y, target.z), Vector3.UP)
		p.position.x = clampf(p.position.x, -8.0, 8.0)
		p.position.z = clampf(p.position.z, -14.0, 14.0)

func _simulate_match_step() -> void:
	if rng.randf() < 0.17:
		var scorer_home := rng.randf() < float(team_strength) / float(team_strength + 66)
		if scorer_home:
			home_score += 1
			coins += 100
			ball.position = Vector3(rng.randf_range(-1.0, 1.0), 0.25, 12.0)
		else:
			away_score += 1
			ball.position = Vector3(rng.randf_range(-1.0, 1.0), 0.25, -12.0)
	else:
		ball.position = Vector3(rng.randf_range(-6.5, 6.5), 0.25, rng.randf_range(-11.0, 11.0))
	_save_game()

func _build_ui() -> void:
	ui = CanvasLayer.new()
	add_child(ui)
	screen_root = Control.new()
	screen_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.add_child(screen_root)

func _clear_ui() -> void:
	for child in screen_root.get_children():
		child.queue_free()

func _make_panel(parent: Control, title_text: String, width: float = 520.0) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(width, 0)
	panel.add_theme_stylebox_override("panel", _panel_style())
	parent.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)
	var title := Label.new()
	title.text = title_text
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", Color.WHITE)
	box.add_child(title)
	return box

func _panel_style() -> StyleBox:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.025, 0.06, 0.1, 0.94)
	style.border_color = Color(0.2, 0.65, 0.95, 0.8)
	style.set_border_width_all(2)
	style.set_corner_radius_all(18)
	style.set_content_margin_all(24)
	return style

func _make_button(parent: VBoxContainer, text_value: String, callback: Callable) -> void:
	var button := Button.new()
	button.text = text_value
	button.custom_minimum_size = Vector2(0, 58)
	button.add_theme_font_size_override("font_size", 22)
	button.add_theme_color_override("font_color", Color.WHITE)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.34, 0.72)
	style.set_corner_radius_all(12)
	style.set_content_margin_all(10)
	button.add_theme_stylebox_override("normal", style)
	var hover := style.duplicate()
	hover.bg_color = Color(0.08, 0.48, 0.9)
	button.add_theme_stylebox_override("hover", hover)
	button.pressed.connect(callback)
	parent.add_child(button)

func _show_home() -> void:
	_clear_ui()
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen_root.add_child(center)
	var box := _make_panel(center, "FOOTBALL MANAGER 3D", 560)
	var subtitle := Label.new()
	subtitle.text = "سرمربی شو؛ باشگاهت رو به قهرمانی برسون"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 20)
	subtitle.add_theme_color_override("font_color", Color(0.75, 0.86, 0.95))
	box.add_child(subtitle)
	_make_button(box, "شروع بازی", _new_career)
	_make_button(box, "ادامه باشگاه", _show_club)
	_make_button(box, "راهنما", _show_help)

func _new_career() -> void:
	var names := ["Tehran United", "Persian FC", "Blue Lions", "Red Falcons", "Shiraz Stars", "Caspian FC"]
	team_name = names[rng.randi_range(0, names.size() - 1)]
	team_strength = rng.randi_range(48, 68)
	coins = 1200
	_save_game()
	_show_club()

func _show_club() -> void:
	_clear_ui()
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen_root.add_child(center)
	var box := _make_panel(center, "باشگاه من", 580)
	var details := Label.new()
	details.text = "تیم: %s\nقدرت تیم: %d\nسکه: %d\n\nبازیکنان تیم در مسابقه به‌صورت خودکار بازی می‌کنند." % [team_name if team_name != "" else "باشگاه جدید", team_strength, coins]
	details.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	details.add_theme_font_size_override("font_size", 22)
	details.add_theme_color_override("font_color", Color(0.88, 0.93, 1))
	box.add_child(details)
	_make_button(box, "شروع مسابقه", _start_match)
	_make_button(box, "تقویت تیم (۵۰۰ سکه)", _upgrade_team)
	_make_button(box, "صفحه اصلی", _show_home)

func _upgrade_team() -> void:
	if coins >= 500:
		coins -= 500
		team_strength = min(team_strength + 3, 99)
		_save_game()
	_show_club()

func _start_match() -> void:
	match_minute = 0
	home_score = 0
	away_score = 0
	match_elapsed = 0
	match_running = true
	ball.position = Vector3.ZERO
	for i in range(players.size()):
		var idx := i if i < 11 else i - 11
		var is_home := i < 11
		players[i].position = Vector3(float((idx % 4) - 1.5) * 2.5, 0, (-7.0 + float(idx / 4) * 4.5) if is_home else (7.0 - float(idx / 4) * 4.5))
	_show_match_ui()

func _show_match_ui() -> void:
	_clear_ui()
	var top := HBoxContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 20
	top.offset_top = 15
	top.offset_right = -20
	top.offset_bottom = 85
	screen_root.add_child(top)
	match_label = Label.new()
	match_label.text = _match_text()
	match_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	match_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	match_label.add_theme_font_size_override("font_size", 28)
	match_label.add_theme_color_override("font_color", Color.WHITE)
	top.add_child(match_label)
	var pause_button := Button.new()
	pause_button.text = "پایان زودهنگام"
	pause_button.custom_minimum_size = Vector2(190, 52)
	pause_button.pressed.connect(_finish_match)
	top.add_child(pause_button)

func _match_text() -> String:
	return "%s  %d - %d  حریف رباتی\nدقیقه %d" % [team_name, home_score, away_score, match_minute]

func _update_match_text() -> void:
	if is_instance_valid(match_label):
		match_label.text = _match_text()

func _finish_match() -> void:
	if not match_running:
		return
	match_running = false
	if home_score > away_score:
		coins += 500
	elif home_score == away_score:
		coins += 250
	else:
		coins += 100
	_save_game()
	_show_result()

func _show_result() -> void:
	_clear_ui()
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen_root.add_child(center)
	var box := _make_panel(center, "نتیجه مسابقه", 560)
	var result := Label.new()
	result.text = "%s\n%d  -  %d\n\nپاداش سکه: %d\nموجودی: %d" % [team_name, home_score, away_score, 500 if home_score > away_score else (250 if home_score == away_score else 100), coins]
	result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result.add_theme_font_size_override("font_size", 26)
	result.add_theme_color_override("font_color", Color.WHITE)
	box.add_child(result)
	_make_button(box, "بازگشت به باشگاه", _show_club)

func _show_help() -> void:
	_clear_ui()
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen_root.add_child(center)
	var box := _make_panel(center, "راهنمای بازی", 620)
	var label := Label.new()
	label.text = "۱) شروع بازی یک باشگاه تصادفی می‌سازد.\n۲) وارد باشگاه شو و مسابقه را شروع کن.\n۳) بازیکنان در زمین خودکار حرکت می‌کنند.\n۴) با برد و مساوی سکه بگیر و قدرت تیم را بالا ببر.\n\nاین نسخه، نمونه اولیه قابل‌بازی است؛ لیگ آنلاین و نقل‌وانتقالات کامل در نسخه‌های بعدی اضافه می‌شوند."
	label.add_theme_font_size_override("font_size", 19)
	label.add_theme_color_override("font_color", Color(0.9, 0.94, 1))
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(label)
	_make_button(box, "بازگشت", _show_home)

func _save_game() -> void:
	var data := {"team_name": team_name, "coins": coins, "team_strength": team_strength}
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(data))

func _load_save() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file:
		var parsed = JSON.parse_string(file.get_as_text())
		if parsed is Dictionary:
			team_name = str(parsed.get("team_name", ""))
			coins = int(parsed.get("coins", 1200))
			team_strength = int(parsed.get("team_strength", 62))
