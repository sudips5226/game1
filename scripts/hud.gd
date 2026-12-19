class_name Hud
extends Control
## Everything drawn on screen: crosshair, health, ammo, score, kill feed,
## touch controls, the start menu and the end-of-match screen. Drawn in code, no image files needed.

signal start_requested(difficulty: int)

const WHITE := Color(1, 1, 1, 0.92)
const SHADOW := Color(0, 0, 0, 0.55)
const RED := Color(1.0, 0.25, 0.2)
const KILL_FEED_TIME := 4.0

var controller: PlayerController
var player: Soldier
var match_node: Match

var _font: Font
var _hitmarker := 0.0
var _hitmarker_kill := false
var _damage_flash := 0.0
var _feed: Array = []               # [text, color, time_left]
var _last_killer_name := ""
var _ended_at := -1.0
var _hurt_marks: Array = []         # [where the shot came from, time left, strength]
var _sound_marks: Array = []        # [world position, kind ("shot"/"step"), time left]
var _menu_open := false
var _menu_page := "main"            # "main", "friends" (host or find a game) or "lobby"
var _menu_choice := 1
var _settings_open := false
var _settings_page := "main"        # "main", "tuning", "graphics" or "loadout"

const GEAR_POS := Vector2(56, 56)
const GEAR_R := 30.0


func setup(p_controller: PlayerController, p_match: Match) -> void:
	controller = p_controller
	player = p_controller.soldier
	match_node = p_match
	_font = ThemeDB.fallback_font
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	controller.hit_confirmed.connect(_on_hit)
	controller.hurt.connect(_on_hurt)
	match_node.kill_feed.connect(_on_kill)
	for s in match_node.soldiers:
		if s.team != player.team:
			s.shot_fired.connect(func(src): _on_enemy_noise(src, "shot", Sfx.GUN_RANGE))
			s.noise_made.connect(func(src, hear): _on_enemy_noise(src, "step", hear))
	match_node.match_ended.connect(func(_w): _ended_at = GameClock.now)


func show_menu(default_difficulty: int) -> void:
	_menu_open = true
	_menu_choice = default_difficulty


func _menu_rects(vs: Vector2) -> Dictionary:
	var card := Vector2(minf(260.0, (vs.x - 120.0) / 3.0), 104.0)
	var gap := 20.0
	var total := card.x * 3 + gap * 2
	var left := vs.x / 2 - total / 2
	var cards: Array[Rect2] = []
	var options: Array[Rect2] = []     # map, gun 1, gun 2
	for i in 3:
		options.append(Rect2(Vector2(left + i * (card.x + gap), vs.y * 0.29), Vector2(card.x, 60)))
		cards.append(Rect2(Vector2(left + i * (card.x + gap), vs.y * 0.49), card))
	var y := vs.y * 0.49 + card.y + 26
	var play := Rect2(Vector2(vs.x / 2 - 300, y), Vector2(290, 70))
	var friends := Rect2(Vector2(vs.x / 2 + 10, y), Vector2(290, 70))
	return {"cards": cards, "options": options, "play": play, "friends": friends}


func _menu_input(event: InputEvent) -> void:
	var pos := Vector2.INF
	if event is InputEventScreenTouch and event.pressed:
		pos = event.position
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		pos = event.position
	elif event is InputEventKey and event.pressed and not event.echo and _menu_page == "main":
		match event.physical_keycode:
			KEY_1, KEY_2, KEY_3:
				_menu_choice = event.physical_keycode - KEY_1
			KEY_LEFT:
				_menu_choice = maxi(0, _menu_choice - 1)
			KEY_RIGHT:
				_menu_choice = mini(2, _menu_choice + 1)
			KEY_ENTER, KEY_SPACE:
				_start()
		return
	if pos == Vector2.INF:
		return
	if _menu_page == "friends":
		_friends_input(pos)
		return
	if _menu_page == "lobby":
		_lobby_input(pos)
		return
	var r := _menu_rects(get_viewport_rect().size)
	if r.friends.has_point(pos):
		_open_friends()
		return
	for i in 3:
		if r.cards[i].has_point(pos):
			_menu_choice = i
	if r.options[0].has_point(pos):
		_next_map()
	elif r.options[1].has_point(pos):
		_cycle_setting("gun0")
		GameSettings.save_settings()
	elif r.options[2].has_point(pos):
		_cycle_setting("gun1")
		GameSettings.save_settings()
	if r.play.has_point(pos):
		_start()


## Switching map rebuilds the scene, so the new map shows behind the menu.
func _next_map() -> void:
	var i := Arena.MAP_ORDER.find(GameSettings.map_id)
	GameSettings.map_id = Arena.MAP_ORDER[(i + 1) % Arena.MAP_ORDER.size()]
	GameSettings.difficulty = _menu_choice
	GameSettings.save_settings()
	get_tree().reload_current_scene()


# --- settings screen --------------------------------------------------------

func _is_gear_tap(event: InputEvent) -> bool:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_P:
		return true
	var pos := Vector2.INF
	if event is InputEventScreenTouch and event.pressed:
		pos = event.position
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		pos = event.position
	return pos != Vector2.INF and pos.distance_to(GEAR_POS) <= GEAR_R * 1.4


func _open_settings() -> void:
	_settings_open = true
	_settings_page = "main"
	controller.touches.clear()
	controller._refresh_touch_state()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if not Net.online():
		get_tree().paused = true   # with friends the match keeps going


func _close_settings() -> void:
	_settings_open = false
	GameSettings.save_settings()
	get_tree().paused = false


## Rows: [label, value text, kind, id]. kind "toggle" = tap the value, "number" / "tune" = - / + buttons,
## "action" = a button that opens something.
func _settings_rows() -> Array:
	if _settings_page == "tuning":
		var rows := []
		for id in GameSettings.TUNING:
			var spec: Dictionary = GameSettings.TUNING[id]
			rows.append([spec.label, spec.fmt % GameSettings.tune(id), "tune", id])
		return rows
	if _settings_page == "graphics":
		return [
			["Frame rate", "%d fps" % GameSettings.fps, "cycle", "fps"],
			["Show frame rate", "On" if GameSettings.show_fps else "Off", "toggle", "show_fps"],
			["Shadows", "On" if GameSettings.shadows else "Off", "toggle", "shadows"],
			["Camera shake", "On" if GameSettings.camera_shake else "Off", "toggle", "shake"],
		]
	if _settings_page == "loadout":
		return [
			["Gun 1 (next spawn)", Weapons.display_name(GameSettings.loadout[0]), "cycle", "gun0"],
			["Gun 2 (next spawn)", Weapons.display_name(GameSettings.loadout[1]), "cycle", "gun1"],
		]
	return [
		["Gyro aiming", "On" if GameSettings.gyro_enabled else "Off", "toggle", "gyro"],
		["Gyro speed", "%.1f" % GameSettings.gyro_speed, "number", "gyro_speed"],
		["Gyro direction", "Inverted" if GameSettings.gyro_inverted else "Normal", "toggle", "gyro_inv"],
		["Touch look speed", "%.1f" % GameSettings.look_speed, "number", "look_speed"],
		["Button layout", "Edit", "action", "edit_layout"],
		["Movement & camera", "Tune", "action", "tuning"],
		["Graphics & feel", "Open", "action", "graphics"],
		["Loadout", "Choose", "action", "loadout"],
	]


## Tap on a "cycle" row: step to the next choice.
func _cycle_setting(id: String) -> void:
	match id:
		"fps":
			var i := GameSettings.FPS_CHOICES.find(GameSettings.fps)
			GameSettings.fps = GameSettings.FPS_CHOICES[(i + 1) % GameSettings.FPS_CHOICES.size()]
			GameSettings.apply_display()
		"gun0":
			GameSettings.loadout[0] = Weapons.next_choice(GameSettings.loadout[0], GameSettings.loadout[1])
			_loadout_changed()
		"gun1":
			GameSettings.loadout[1] = Weapons.next_choice(GameSettings.loadout[1], GameSettings.loadout[0])
			_loadout_changed()


## New guns take effect the next time you spawn (right away if you're waiting to respawn).
func _loadout_changed() -> void:
	if not player.alive or not match_node.started:
		player.loadout = Weapons.sanitize(GameSettings.loadout)
	else:
		_pending_loadout = true


var _pending_loadout := false


func _settings_layout(vs: Vector2) -> Dictionary:
	var w := minf(620.0, vs.x - 80)
	var x := vs.x / 2 - w / 2
	var y := vs.y * 0.14
	var rows: Array = []
	for i in _settings_rows().size():
		var ry := y + 20 + i * 56
		rows.append({
			"label": Vector2(x, ry + 36),
			"value": Rect2(Vector2(x + w - 250, ry), Vector2(250, 48)),
			"minus": Rect2(Vector2(x + w - 250, ry), Vector2(64, 48)),
			"plus": Rect2(Vector2(x + w - 64, ry), Vector2(64, 48)),
		})
	var bottom := y + 20 + maxi(rows.size(), 4) * 56 + 10
	return {
		"rows": rows,
		"resume": Rect2(Vector2(vs.x / 2 + 10, bottom), Vector2(220, 60)),
		"quit": Rect2(Vector2(vs.x / 2 - 230, bottom), Vector2(220, 60)),
	}


func _settings_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode in [KEY_ESCAPE, KEY_P]:
		_close_settings()
		return
	var pos := Vector2.INF
	if event is InputEventScreenTouch and event.pressed:
		pos = event.position
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		pos = event.position
	if pos == Vector2.INF:
		return
	var l := _settings_layout(get_viewport_rect().size)
	var defs := _settings_rows()
	for i in defs.size():
		var r: Dictionary = l.rows[i]
		var id: String = defs[i][3]
		if defs[i][2] == "action" and r.value.has_point(pos):
			if id == "edit_layout":
				_open_editor()
			elif id in ["tuning", "graphics", "loadout"]:
				_settings_page = id
				return
		elif defs[i][2] == "cycle" and r.value.has_point(pos):
			_cycle_setting(id)
		elif defs[i][2] == "toggle" and r.value.has_point(pos):
			match id:
				"gyro":
					GameSettings.gyro_enabled = not GameSettings.gyro_enabled
				"gyro_inv":
					GameSettings.gyro_inverted = not GameSettings.gyro_inverted
				"show_fps":
					GameSettings.show_fps = not GameSettings.show_fps
				"shake":
					GameSettings.camera_shake = not GameSettings.camera_shake
				"shadows":
					GameSettings.shadows = not GameSettings.shadows
					for sun in get_tree().get_nodes_in_group("sun"):
						sun.shadow_enabled = GameSettings.shadows
						if sun.has_meta("indoor"):
							sun.visible = GameSettings.shadows
		elif defs[i][2] == "tune":
			var spec: Dictionary = GameSettings.TUNING[id]
			if r.minus.has_point(pos):
				GameSettings.set_tune(id, GameSettings.tune(id) - spec.step)
			elif r.plus.has_point(pos):
				GameSettings.set_tune(id, GameSettings.tune(id) + spec.step)
		elif defs[i][2] == "number":
			var step := 0.0
			if r.minus.has_point(pos):
				step = -0.2
			elif r.plus.has_point(pos):
				step = 0.2
			if step != 0.0:
				match id:
					"gyro_speed":
						GameSettings.gyro_speed = clampf(snappedf(GameSettings.gyro_speed + step, 0.1), 0.4, 4.0)
					"look_speed":
						GameSettings.look_speed = clampf(snappedf(GameSettings.look_speed + step, 0.1), 0.4, 3.0)
	if _settings_page != "main":
		if l.resume.has_point(pos):
			_settings_page = "main"      # BACK
		elif l.quit.has_point(pos) and _settings_page == "tuning":
			GameSettings.tuning.clear()  # RESET to defaults
		return
	if l.resume.has_point(pos):
		_close_settings()
	elif l.quit.has_point(pos):
		_close_settings()
		if Net.online():
			Net.instance.leave()
			get_tree().change_scene_to_file("res://scenes/main.tscn")
		else:
			get_tree().reload_current_scene()


func _draw_settings(vs: Vector2) -> void:
	draw_rect(Rect2(Vector2.ZERO, vs), Color(0.05, 0.06, 0.08, 0.82))
	var title: String = {"tuning": "MOVEMENT & CAMERA", "graphics": "GRAPHICS & FEEL", "loadout": "LOADOUT"}.get(_settings_page, "SETTINGS")
	_text(title, Vector2(vs.x / 2, vs.y * 0.14), 36, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	var l := _settings_layout(vs)
	var defs := _settings_rows()
	for i in defs.size():
		var r: Dictionary = l.rows[i]
		_text(defs[i][0], r.label, 24, WHITE)
		if defs[i][2] == "action" or defs[i][2] == "cycle":
			draw_rect(r.value, Color(0.3, 0.5, 0.9, 0.8) if defs[i][2] == "action" else Color(0.85, 0.55, 0.2, 0.8))
			draw_rect(r.value, Color(1, 1, 1, 0.4), false, 2.0)
			_text(defs[i][1], r.value.get_center() + Vector2(0, 9), 24, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		elif defs[i][2] == "toggle":
			var on: bool = defs[i][1] in ["On", "Inverted"]
			draw_rect(r.value, Color(0.25, 0.75, 0.4, 0.85) if on else Color(1, 1, 1, 0.12))
			draw_rect(r.value, Color(1, 1, 1, 0.4), false, 2.0)
			_text(defs[i][1], r.value.get_center() + Vector2(0, 9), 24, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		else:
			for b in [r.minus, r.plus]:
				draw_rect(b, Color(1, 1, 1, 0.15))
				draw_rect(b, Color(1, 1, 1, 0.4), false, 2.0)
			_text("-", r.minus.get_center() + Vector2(0, 11), 32, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
			_text("+", r.plus.get_center() + Vector2(0, 11), 32, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
			_text(defs[i][1], r.value.get_center() + Vector2(0, 9), 24, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	var sub := _settings_page != "main"
	draw_rect(l.resume, Color(0.25, 0.75, 0.4, 0.9))
	_text("BACK" if sub else "RESUME", l.resume.get_center() + Vector2(0, 10), 26, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	if not sub or _settings_page == "tuning":
		draw_rect(l.quit, Color(0.8, 0.25, 0.2, 0.8))
		_text("RESET" if sub else "QUIT MATCH", l.quit.get_center() + Vector2(0, 10), 22, WHITE, HORIZONTAL_ALIGNMENT_CENTER)


func _start() -> void:
	_menu_open = false
	start_requested.emit(_menu_choice)


## Like PUBG Mobile's sound visuals: enemy gunshots and footsteps you could hear show up
## as markers around the crosshair, pointing the way the sound came from.
func _on_enemy_noise(src: Soldier, kind: String, hear_range: float) -> void:
	if not player.alive or src.global_position.distance_to(player.global_position) > hear_range:
		return
	# one marker per source: refresh it instead of stacking
	for m in _sound_marks:
		if m[3] == src and m[1] == kind:
			m[0] = src.global_position
			m[2] = 1.2
			return
	_sound_marks.append([src.global_position, kind, 1.2, src])


func _draw_sound_marks(c: Vector2) -> void:
	var cam := controller.camera
	var forward := -cam.global_basis.z
	var cam_yaw := atan2(-forward.x, -forward.z)
	for m in _sound_marks:
		var to: Vector3 = m[0] - player.global_position
		var dist := to.length()
		var angle := wrapf(atan2(-to.x, -to.z) - cam_yaw, -PI, PI)  # 0 = straight ahead, + = to the left
		var screen_dir := Vector2(-sin(angle), -cos(angle))
		var alpha := clampf(m[2], 0.0, 1.0)
		var shot: bool = m[1] == "shot"
		var radius := 150.0 if shot else 118.0
		var col := Color(1.0, 0.45, 0.3, 0.85 * alpha) if shot else Color(1, 1, 1, 0.8 * alpha)
		var span := 0.32 if shot else 0.24
		var mid := atan2(screen_dir.y, screen_dir.x)
		# closer sounds draw thicker
		var width := lerpf(7.0, 3.0, clampf(dist / (40.0 if shot else 16.0), 0.0, 1.0))
		draw_arc(c, radius, mid - span / 2, mid + span / 2, 16, col, width)
		if shot:
			draw_circle(c + screen_dir * (radius + 12), 4.0, col)
		else:
			for k in [-1.0, 1.0]:
				draw_circle(c + screen_dir.rotated(k * 0.06) * (radius - 14), 3.0, col)


func _on_hit(killed: bool, _headshot: bool) -> void:
	_hitmarker = 0.18 if killed else 0.12
	_hitmarker_kill = killed


func _on_hurt(amount: float, dir: Vector3) -> void:
	_damage_flash = 0.45
	if dir != Vector3.ZERO:
		_hurt_marks.append([player.global_position + dir * 10.0, 1.6, clampf(amount / 40.0, 0.4, 1.0)])
		if _hurt_marks.size() > 4:
			_hurt_marks.pop_front()


## Red arcs near the screen edge pointing to where you were shot from (like PUBG).
func _draw_hurt_marks(c: Vector2) -> void:
	var cam := controller.camera
	var forward := -cam.global_basis.z
	var cam_yaw := atan2(-forward.x, -forward.z)
	for m in _hurt_marks:
		var to: Vector3 = m[0] - player.global_position
		var angle := wrapf(atan2(-to.x, -to.z) - cam_yaw, -PI, PI)
		var mid := atan2(-cos(angle), -sin(angle))
		var alpha := clampf(m[1], 0.0, 1.0)
		draw_arc(c, 205.0, mid - 0.32, mid + 0.32, 24, Color(1.0, 0.12, 0.08, 0.85 * alpha), 6.0 + 6.0 * m[2])


func _on_kill(killer: Soldier, victim: Soldier, headshot: bool) -> void:
	var killer_name := killer.display_name if killer else "?"
	var how := Weapons.short_name(victim.last_damage_weapon) if victim.last_damage_weapon != "" else ">"
	if killer == victim:
		killer_name = victim.display_name
		how = "own " + how
	var text := "%s  [%s]  %s%s" % [killer_name, how, victim.display_name, "  (head)" if headshot else ""]
	var color: Color = Soldier.TEAM_COLORS[killer.team] if killer else WHITE
	_feed.push_front([text, color, KILL_FEED_TIME])
	if _feed.size() > 4:
		_feed.pop_back()
	if victim == player:
		_last_killer_name = killer_name


func _process(delta: float) -> void:
	if _menu_open and _menu_page == "lobby" and not Net.online():
		_menu_page = "friends"     # couldn't connect, or the host left
		Net.get_or_create(get_tree()).start_scan()
	if _pending_loadout and not player.alive:
		_pending_loadout = false
		player.loadout = Weapons.sanitize(GameSettings.loadout)
	_hitmarker = maxf(0.0, _hitmarker - delta)
	_damage_flash = maxf(0.0, _damage_flash - delta)
	for e in _feed:
		e[2] -= delta
	_feed = _feed.filter(func(e): return e[2] > 0.0)
	for m in _hurt_marks:
		m[1] -= delta
	_hurt_marks = _hurt_marks.filter(func(m): return m[1] > 0.0)
	for m in _sound_marks:
		m[2] -= delta
	_sound_marks = _sound_marks.filter(func(m): return m[2] > 0.0)
	queue_redraw()


func _input(event: InputEvent) -> void:
	if _menu_open:
		_menu_input(event)
		get_viewport().set_input_as_handled()
		return
	if _settings_open:
		if _editing:
			_editor_input(event)
		else:
			_settings_input(event)
		get_viewport().set_input_as_handled()
		return
	if match_node.started and not match_node.is_over() and _is_gear_tap(event):
		_open_settings()
		get_viewport().set_input_as_handled()
		return
	if not match_node.is_over() or GameClock.now - _ended_at < 1.5:
		return
	var tapped: bool = (event is InputEventScreenTouch and event.pressed) \
		or (event is InputEventMouseButton and event.pressed) \
		or (event is InputEventKey and event.pressed)
	if tapped:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		if Net.is_host():
			Net.instance.back_to_lobby()
		elif not Net.online():
			get_tree().reload_current_scene()


# --- drawing ----------------------------------------------------------------

func _draw() -> void:
	var size := get_viewport_rect().size
	if _menu_open:
		_draw_menu(size)
		return
	if not match_node.started:
		return
	if _settings_open:
		if _editing:
			_draw_editor(size)
		else:
			_draw_settings(size)
		return
	if _damage_flash > 0.0:
		_draw_damage_edges(size, _damage_flash / 0.45)
	if match_node.is_over():
		_draw_end_screen(size)
		return
	_draw_score(size)
	_draw_feed(size)
	if player.alive:
		_draw_grenade_arc()
		_draw_sound_marks(size / 2)
		_draw_hurt_marks(size / 2)
		_draw_crosshair(size / 2)
		_draw_health(size)
		_draw_ammo(size)
		if player.is_protected():
			_text("SPAWN PROTECTION", Vector2(size.x / 2, size.y / 2 + 70), 18, Color(0.6, 0.9, 1.0), HORIZONTAL_ALIGNMENT_CENTER)
	else:
		_draw_dead(size)
	if controller.touch_mode:
		_draw_touch_controls()
	_draw_gear()
	if player.alive and player.blindness() > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, player.blindness()))
	if GameSettings.show_fps:
		_text("%d FPS" % Engine.get_frames_per_second(), Vector2(96, 64), 16, Color(1, 1, 1, 0.85))


func _text(t: String, pos: Vector2, font_size: int, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var width := -1.0
	var p := pos
	if align == HORIZONTAL_ALIGNMENT_CENTER:
		width = 800.0
		p.x -= 400.0
	elif align == HORIZONTAL_ALIGNMENT_RIGHT:
		width = 800.0
		p.x -= 800.0
	draw_string(_font, p + Vector2(2, 2), t, align, width, font_size, SHADOW)
	draw_string(_font, p, t, align, width, font_size, color)


func _draw_crosshair(c: Vector2) -> void:
	var color := RED if controller.crosshair_on_enemy else WHITE
	if player.aiming and player.weapon_id() == "sniper":
		_draw_sniper_scope(c)
	elif player.aiming:
		# red-dot sight
		draw_arc(c, 18.0, 0, TAU, 40, Color(0, 0, 0, 0.5), 5.0)
		draw_arc(c, 18.0, 0, TAU, 40, Color(0.2, 0.2, 0.22, 0.9), 3.0)
		draw_circle(c, 3.0, Color(1.0, 0.15, 0.1))
	elif player.weapon_id() == "shotgun":
		# circle showing the pellet spread
		var r := _spread_pixels(player.current_spread_deg())
		draw_arc(c, r, 0, TAU, 48, SHADOW, 4.0)
		draw_arc(c, r, 0, TAU, 48, color, 2.0)
		draw_circle(c, 1.8, color)
	else:
		# the gap widens with the current spread (moving, jumping, spraying)
		var gap := clampf(_spread_pixels(player.current_spread_deg()), 6.0, 60.0)
		var arm := 10.0
		for d in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			draw_line(c + d * gap, c + d * (gap + arm), SHADOW, 4.0)
			draw_line(c + d * gap, c + d * (gap + arm), color, 2.0)
		draw_circle(c, 1.8, color)
	if _hitmarker > 0.0:
		var hc := RED if _hitmarker_kill else WHITE
		var s := 14.0 if _hitmarker_kill else 10.0
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			draw_line(c + d * 6.0, c + d * s, hc, 3.0)


## 4x scope: black all around a round view, with crosshairs.
func _draw_sniper_scope(c: Vector2) -> void:
	var vs := get_viewport_rect().size
	var r := vs.y * 0.45
	var w := vs.x * 1.5
	draw_arc(c, r + w / 2, 0, TAU, 96, Color(0, 0, 0), w)
	draw_arc(c, r, 0, TAU, 96, Color(0.1, 0.1, 0.1), 6.0)
	var ink := Color(0, 0, 0, 0.9)
	draw_line(c + Vector2(-r, 0), c + Vector2(-14, 0), ink, 2.0)
	draw_line(c + Vector2(14, 0), c + Vector2(r, 0), ink, 2.0)
	draw_line(c + Vector2(0, -r), c + Vector2(0, -14), ink, 2.0)
	draw_line(c + Vector2(0, 14), c + Vector2(0, r), ink, 2.0)
	for k in [1, 2, 3]:
		draw_line(c + Vector2(-6, 26.0 * k), c + Vector2(6, 26.0 * k), ink, 2.0)   # drop marks
	draw_circle(c, 2.0, RED if controller.crosshair_on_enemy else Color(1.0, 0.15, 0.1))


## While holding a grenade: dots showing where it will fly and a ring where it lands.
func _draw_grenade_arc() -> void:
	var arc := controller.grenade_arc
	if arc.size() < 2:
		return
	var cam := controller.camera
	var col := Color(1.0, 0.85, 0.35, 0.9)
	match player.nade_type:
		"smoke":
			col = Color(0.85, 0.9, 1.0, 0.9)
		"flash":
			col = Color(1, 1, 1, 0.95)
	for i in range(1, arc.size(), 2):
		if not cam.is_position_behind(arc[i]):
			draw_circle(cam.unproject_position(arc[i]), 3.5, col)
	var land: Vector3 = arc[arc.size() - 1]
	if not cam.is_position_behind(land):
		var p := cam.unproject_position(land)
		var edge := cam.unproject_position(land + cam.global_basis.x * (Grenade.FRAG_RADIUS * 0.5 if player.nade_type == "frag" else 1.0))
		draw_arc(p, clampf(p.distance_to(edge), 8.0, 140.0), 0, TAU, 32, col, 3.0)
	if player.nade_type == "frag":
		var left := maxf(0.0, float(Grenade.FUSE.frag) - player.cook_time)
		var vs := get_viewport_rect().size
		_text("%.1f" % left, vs / 2 + Vector2(0, -60), 26, RED if left < 1.2 else WHITE, HORIZONTAL_ALIGNMENT_CENTER)


## How many pixels a spread angle covers on screen at the current zoom.
func _spread_pixels(deg: float) -> float:
	var cam := controller.camera
	var half_h := get_viewport_rect().size.y / 2
	return half_h * tan(deg_to_rad(deg)) / tan(deg_to_rad(cam.fov / 2))


func _draw_health(size: Vector2) -> void:
	var w := 300.0
	var pos := Vector2(size.x / 2 - w / 2, size.y - 42)
	draw_rect(Rect2(pos, Vector2(w, 16)), Color(0, 0, 0, 0.5))
	var frac := player.health / Soldier.MAX_HEALTH
	var col := Color(0.35, 0.9, 0.45) if frac > 0.5 else (Color(1.0, 0.8, 0.2) if frac > 0.25 else RED)
	draw_rect(Rect2(pos + Vector2(2, 2), Vector2((w - 4) * frac, 12)), col)
	_text("%d" % ceili(player.health), pos + Vector2(w + 10, 15), 18, WHITE)


func _draw_ammo(size: Vector2) -> void:
	var pos := Vector2(size.x / 2 + 230, size.y - 26)
	_text(str(player.weapon("name")), pos + Vector2(0, -30), 15, Color(1, 1, 1, 0.75))
	if player.switching_left > 0.0:
		_text("SWITCHING", pos, 22, Color(1.0, 0.8, 0.3))
	elif player.reloading:
		_text("RELOADING", pos, 22, Color(1.0, 0.8, 0.3))
	else:
		var col := RED if player.ammo <= player.mag_size() / 5 else WHITE
		_text("%d / %d" % [player.ammo, player.mag_size()], pos, 26, col)


func _draw_score(size: Vector2) -> void:
	var c := Vector2(size.x / 2, 14)
	var box := Vector2(90, 44)
	for team in 2:
		var x := c.x - box.x - 50 if team == 0 else c.x + 50
		var col: Color = Soldier.TEAM_COLORS[team]
		draw_rect(Rect2(Vector2(x, c.y), box), Color(col, 0.85))
		_text(str(match_node.scores[team]), Vector2(x + box.x / 2, c.y + 34), 30, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	var t := int(ceil(match_node.time_left))
	_text("%d:%02d" % [t / 60, t % 60], Vector2(c.x, c.y + 26), 20, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_text("First to %d" % match_node.kill_target, Vector2(c.x, c.y + 46), 13, Color(1, 1, 1, 0.7), HORIZONTAL_ALIGNMENT_CENTER)


func _draw_feed(size: Vector2) -> void:
	var y := 28.0
	for e in _feed:
		var alpha := clampf(e[2], 0.0, 1.0)
		_text(e[0], Vector2(size.x - 20, y), 16, Color(e[1], alpha), HORIZONTAL_ALIGNMENT_RIGHT)
		y += 22.0


func _draw_dead(size: Vector2) -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.35))
	var c := size / 2
	if _last_killer_name != "":
		_text("Killed by %s" % _last_killer_name, c + Vector2(0, -20), 30, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_text("Back in %.1f" % match_node.respawn_time_left(player), c + Vector2(0, 22), 22, Color(1, 1, 1, 0.8), HORIZONTAL_ALIGNMENT_CENTER)


func _draw_damage_edges(size: Vector2, strength: float) -> void:
	var col := Color(RED, 0.45 * strength)
	var t := 40.0
	draw_rect(Rect2(0, 0, size.x, t), col)
	draw_rect(Rect2(0, size.y - t, size.x, t), col)
	draw_rect(Rect2(0, 0, t, size.y), col)
	draw_rect(Rect2(size.x - t, 0, t, size.y), col)


func _draw_touch_controls() -> void:
	var l := controller.layout()
	# movement stick
	var stick := controller.move_stick()
	var r := PlayerController.STICK_RADIUS
	if stick.is_empty():
		var hint := Vector2(170, l.size.y - 170)
		draw_arc(hint, r, 0, TAU, 48, Color(1, 1, 1, 0.18), 3.0)
		_text("MOVE", hint + Vector2(0, 6), 16, Color(1, 1, 1, 0.3), HORIZONTAL_ALIGNMENT_CENTER)
	else:
		var off: Vector2 = (stick.pos - stick.origin).limit_length(r * (PlayerController.SPRINT_PUSH + 0.3))
		draw_circle(stick.origin, r, Color(1, 1, 1, 0.12))
		draw_arc(stick.origin, r, 0, TAU, 48, Color(1, 1, 1, 0.35), 3.0)
		# sprint zone above the stick
		var run_pos: Vector2 = stick.origin + Vector2(0, -r * (PlayerController.SPRINT_PUSH + 0.25))
		var running := player.sprinting
		draw_circle(run_pos, 26.0, Color(0.3, 0.9, 0.5, 0.6) if running else Color(1, 1, 1, 0.12))
		_text("RUN", run_pos + Vector2(0, 6), 14, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		draw_circle(stick.origin + off, 34.0, Color(1, 1, 1, 0.5))
	for id in l.buttons:
		_draw_button(id, l.buttons[id], _button_active(id))


func _button_active(id: String) -> bool:
	match id:
		"fire", "fire_left":
			return player.trigger_held
		"crouch":
			return player.crouching
		"lean_left":
			return player.lean_target < 0.0
		"lean_right":
			return player.lean_target > 0.0
		"reload":
			return player.reloading
		"scope":
			return player.aiming
		"prone":
			return player.prone
		"eye":
			return controller.free_looking
		"grenade":
			return player.cooking
	return false


func _draw_button(id: String, b: Dictionary, active: bool) -> void:
	var is_fire := id.begins_with("fire")
	var fill := Color(1, 1, 1, 0.14)
	if is_fire:
		fill = Color(1, 0.3, 0.25, 0.55 if active else 0.32)
	elif active:
		fill = Color(0.3, 0.9, 0.5, 0.5)
	draw_circle(b.pos, b.r, fill)
	draw_arc(b.pos, b.r, 0, TAU, 40, Color(1, 1, 1, 0.55), 2.5 if is_fire else 2.0)
	var fs := int(clampf(b.r * 0.36, 11.0, 24.0))
	var label: String = b.label
	if id == "grenade" and player:
		var n: int = player.nades.get(player.nade_type, 0)
		label = "%s %d" % [Grenade.LABELS[player.nade_type], n]
		fs = int(clampf(b.r * 0.3, 11.0, 20.0))
	_text(label, b.pos + Vector2(0, fs * 0.35), fs, WHITE, HORIZONTAL_ALIGNMENT_CENTER)


# --- button layout editor -------------------------------------------------------

var _editing := false
var _edit_selected := ""
var _edit_drag_index := -1
var _edit_drag_offset := Vector2.ZERO


func _open_editor() -> void:
	_editing = true
	_edit_selected = ""


func _editor_bar(vs: Vector2) -> Dictionary:
	var y := 14.0
	return {
		"smaller": Rect2(Vector2(vs.x / 2 - 250, y), Vector2(110, 54)),
		"bigger": Rect2(Vector2(vs.x / 2 - 130, y), Vector2(110, 54)),
		"reset": Rect2(Vector2(vs.x / 2 + 10, y), Vector2(120, 54)),
		"done": Rect2(Vector2(vs.x / 2 + 140, y), Vector2(110, 54)),
	}


func _editor_input(event: InputEvent) -> void:
	var vs := get_viewport_rect().size
	var pressed := false
	var released := false
	var pos := Vector2.INF
	var index := 0
	if event is InputEventScreenTouch:
		pos = event.position
		index = event.index
		pressed = event.pressed
		released = not event.pressed
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		pos = event.position
		pressed = event.pressed
		released = not event.pressed
	elif event is InputEventScreenDrag or event is InputEventMouseMotion:
		if _edit_drag_index >= 0 and _edit_selected != "":
			var p: Vector2 = event.position
			var b: Dictionary = ControlsLayout.buttons(vs)[_edit_selected]
			var new_pos: Vector2 = (p + _edit_drag_offset).clamp(Vector2(b.r, b.r), vs - Vector2(b.r, b.r))
			ControlsLayout.set_custom(_edit_selected, new_pos, ControlsLayout.scale_of(_edit_selected), vs)
		return
	if released:
		_edit_drag_index = -1
		return
	if not pressed:
		return
	var bar := _editor_bar(vs)
	if bar.done.has_point(pos):
		_editing = false
		GameSettings.save_settings()
		return
	if bar.reset.has_point(pos):
		GameSettings.layout.clear()
		return
	if _edit_selected != "" and (bar.smaller.has_point(pos) or bar.bigger.has_point(pos)):
		var sc := ControlsLayout.scale_of(_edit_selected) + (0.1 if bar.bigger.has_point(pos) else -0.1)
		var cur: Dictionary = ControlsLayout.buttons(vs)[_edit_selected]
		ControlsLayout.set_custom(_edit_selected, cur.pos, sc, vs)
		return
	var buttons := ControlsLayout.buttons(vs)
	_edit_selected = ""
	for id in buttons:
		if pos.distance_to(buttons[id].pos) <= buttons[id].r * 1.1:
			_edit_selected = id
			_edit_drag_index = index
			_edit_drag_offset = buttons[id].pos - pos


func _draw_editor(vs: Vector2) -> void:
	draw_rect(Rect2(Vector2.ZERO, vs), Color(0.05, 0.06, 0.08, 0.55))
	_text("Drag a button to move it. Select one, then use Smaller / Bigger.", Vector2(vs.x / 2, 100), 18,
		Color(1, 1, 1, 0.8), HORIZONTAL_ALIGNMENT_CENTER)
	var buttons := ControlsLayout.buttons(vs)
	for id in buttons:
		_draw_button(id, buttons[id], id == _edit_selected)
		if id == _edit_selected:
			draw_arc(buttons[id].pos, buttons[id].r + 6, 0, TAU, 40, Color(1.0, 0.85, 0.3), 3.0)
	var hint := Vector2(170, vs.y - 170)
	draw_arc(hint, PlayerController.STICK_RADIUS, 0, TAU, 48, Color(1, 1, 1, 0.25), 3.0)
	_text("MOVE (anywhere on the left)", hint + Vector2(0, 6), 14, Color(1, 1, 1, 0.5), HORIZONTAL_ALIGNMENT_CENTER)
	var bar := _editor_bar(vs)
	var has_sel := _edit_selected != ""
	for key in ["smaller", "bigger"]:
		draw_rect(bar[key], Color(1, 1, 1, 0.2 if has_sel else 0.07))
		_text("Smaller" if key == "smaller" else "Bigger", bar[key].get_center() + Vector2(0, 8), 20,
			WHITE if has_sel else Color(1, 1, 1, 0.35), HORIZONTAL_ALIGNMENT_CENTER)
	draw_rect(bar.reset, Color(0.8, 0.25, 0.2, 0.8))
	_text("Reset all", bar.reset.get_center() + Vector2(0, 8), 20, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	draw_rect(bar.done, Color(0.25, 0.75, 0.4, 0.9))
	_text("Done", bar.done.get_center() + Vector2(0, 8), 22, WHITE, HORIZONTAL_ALIGNMENT_CENTER)


func _draw_menu(vs: Vector2) -> void:
	draw_rect(Rect2(Vector2.ZERO, vs), Color(0.05, 0.06, 0.08, 0.6))
	if _menu_page == "friends":
		_draw_friends(vs)
		return
	if _menu_page == "lobby":
		_draw_lobby(vs)
		return
	_text("WAREHOUSE", Vector2(vs.x / 2, vs.y * 0.14), 60, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_text("4 v 4  ·  First to %d kills  ·  Offline" % match_node.kill_target, Vector2(vs.x / 2, vs.y * 0.14 + 36),
		20, Color(1, 1, 1, 0.7), HORIZONTAL_ALIGNMENT_CENTER)
	var r := _menu_rects(vs)
	var option_names := ["MAP", "GUN 1", "GUN 2"]
	var option_values := [Arena.MAPS[GameSettings.map_id].name, Weapons.display_name(GameSettings.loadout[0]),
		Weapons.display_name(GameSettings.loadout[1])]
	for i in 3:
		var o: Rect2 = r.options[i]
		draw_rect(o, Color(1, 1, 1, 0.1))
		draw_rect(o, Color(1, 1, 1, 0.35), false, 2.0)
		_text(option_names[i], o.position + Vector2(o.size.x / 2, 19), 13, Color(1, 1, 1, 0.6), HORIZONTAL_ALIGNMENT_CENTER)
		_text(option_values[i] + "  >", o.position + Vector2(o.size.x / 2, 47), 21, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_text("Bots", Vector2(vs.x / 2, vs.y * 0.49 - 12), 18, Color(1, 1, 1, 0.7), HORIZONTAL_ALIGNMENT_CENTER)
	for i in 3:
		var rect: Rect2 = r.cards[i]
		var chosen := i == _menu_choice
		draw_rect(rect, Color(0.95, 0.55, 0.15, 0.85) if chosen else Color(1, 1, 1, 0.1))
		draw_rect(rect, Color(1, 1, 1, 0.8 if chosen else 0.3), false, 2.0)
		var c := rect.get_center()
		_text(BotProfiles.DIFFICULTY_NAMES[i], Vector2(c.x, rect.position.y + 40), 28, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		_wrapped(BotProfiles.DIFFICULTY_HINTS[i], Rect2(rect.position + Vector2(12, 52), Vector2(rect.size.x - 24, 50)), 14)
	draw_rect(r.play, Color(0.25, 0.75, 0.4, 0.9))
	_text("PLAY vs BOTS", r.play.get_center() + Vector2(0, 11), 30, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	draw_rect(r.friends, Color(0.3, 0.5, 0.9, 0.9))
	_text("PLAY WITH FRIENDS", r.friends.get_center() + Vector2(0, 10), 26, WHITE, HORIZONTAL_ALIGNMENT_CENTER)


func _wrapped(t: String, rect: Rect2, font_size: int) -> void:
	draw_multiline_string(_font, rect.position + Vector2(0, font_size), t, HORIZONTAL_ALIGNMENT_CENTER,
		rect.size.x, font_size, 3, Color(1, 1, 1, 0.85))


func _draw_gear() -> void:
	draw_circle(GEAR_POS, GEAR_R, Color(0, 0, 0, 0.35))
	draw_arc(GEAR_POS, GEAR_R, 0, TAU, 32, Color(1, 1, 1, 0.5), 2.0)
	# simple gear: a ring with teeth
	draw_arc(GEAR_POS, 10.0, 0, TAU, 24, WHITE, 4.0)
	for i in 8:
		var a := i * TAU / 8.0
		var d := Vector2(cos(a), sin(a))
		draw_line(GEAR_POS + d * 12.0, GEAR_POS + d * 18.0, WHITE, 4.0)


func _draw_end_screen(size: Vector2) -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.6))
	var c := size / 2
	var title := "DRAW"
	var col := WHITE
	if match_node.winner == player.team:
		title = "VICTORY"
		col = Color(0.4, 1.0, 0.5)
	elif match_node.winner >= 0:
		title = "DEFEAT"
		col = RED
	_text(title, Vector2(c.x, size.y * 0.16), 56, col, HORIZONTAL_ALIGNMENT_CENTER)
	_text("%s %d  -  %d %s" % [Match.TEAM_NAMES[0], match_node.scores[0], match_node.scores[1], Match.TEAM_NAMES[1]],
		Vector2(c.x, size.y * 0.16 + 40), 26, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_draw_player_table(size)
	if GameClock.now - _ended_at >= 1.5:
		var again := "Tap to play again"
		if Net.is_host():
			again = "Tap to go back to the lobby"
		elif Net.online():
			again = "Waiting for the host..."
		_text(again, Vector2(c.x, size.y - 30), 22, Color(1, 1, 1, 0.8), HORIZONTAL_ALIGNMENT_CENTER)


## Who played how: each bot's skill and style, with kills and deaths.
func _draw_player_table(size: Vector2) -> void:
	var col_w := minf(420.0, size.x / 2 - 40)
	for team in 2:
		var x := size.x / 2 - col_w - 20 if team == 0 else size.x / 2 + 20
		var y := size.y * 0.16 + 90
		var rows: Array = match_node.soldiers.filter(func(s): return s.team == team)
		rows.sort_custom(func(a, b): return match_node.kills.get(a, 0) > match_node.kills.get(b, 0))
		draw_rect(Rect2(Vector2(x, y - 22), Vector2(col_w, 4)), Soldier.TEAM_COLORS[team])
		for s in rows:
			var who: String = s.display_name
			var info := "You"
			if s != player and s.has_meta("human"):
				info = "Player"
			elif match_node.brains.has(s) and s != player:
				var b: BotBrain = match_node.brains[s]
				info = "%s · %s" % [BotProfiles.skill_label(b.skill), BotProfiles.STYLE_NAMES[b.style]]
			elif s != player:
				info = "Bot"
			var line_col := Color(1.0, 0.9, 0.5) if s == player else WHITE
			_text(who, Vector2(x, y + 8), 20, line_col)
			_text(info, Vector2(x + 110, y + 8), 15, Color(1, 1, 1, 0.65))
			_text("%d / %d" % [match_node.kills.get(s, 0), match_node.deaths.get(s, 0)], Vector2(x + col_w, y + 8), 20,
				line_col, HORIZONTAL_ALIGNMENT_RIGHT)
			y += 34


# --- playing with friends: host or find a game, then the lobby ---------------------------------

func _open_friends() -> void:
	_menu_page = "friends"
	Net.get_or_create(get_tree()).start_scan()


## Shows the lobby (after hosting, joining, or coming back from a match with friends).
func open_lobby() -> void:
	_menu_open = true
	_menu_page = "lobby"
	if Net.instance:
		Net.instance.stop_scan()


func _friends_rects(vs: Vector2) -> Dictionary:
	var games: Array[Rect2] = []
	for k in 4:
		games.append(Rect2(Vector2(vs.x / 2 - 320, vs.y * 0.53 + k * 62), Vector2(640, 54)))
	return {
		"host": Rect2(Vector2(vs.x / 2 - 170, vs.y * 0.3), Vector2(340, 66)),
		"games": games,
		"back": Rect2(Vector2(40, vs.y - 90), Vector2(200, 60)),
	}


func _friends_input(pos: Vector2) -> void:
	var net := Net.get_or_create(get_tree())
	var r := _friends_rects(get_viewport_rect().size)
	if r.back.has_point(pos):
		net.stop_scan()
		net.leave()
		_menu_page = "main"
		return
	if r.host.has_point(pos):
		GameSettings.difficulty = _menu_choice
		if net.host():
			open_lobby()
		return
	var ips := net.found_games.keys()
	for k in mini(ips.size(), 4):
		if r.games[k].has_point(pos):
			net.join(ips[k])
			open_lobby()
			return


func _draw_friends(vs: Vector2) -> void:
	var net := Net.instance
	_text("PLAY WITH FRIENDS", Vector2(vs.x / 2, vs.y * 0.13), 46, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_text("Everyone joins the same Wi-Fi, or one phone turns on Personal Hotspot and the others join it.",
		Vector2(vs.x / 2, vs.y * 0.13 + 36), 17, Color(1, 1, 1, 0.75), HORIZONTAL_ALIGNMENT_CENTER)
	_text("No internet needed. Up to 8 players; bots fill the empty spots.",
		Vector2(vs.x / 2, vs.y * 0.13 + 60), 17, Color(1, 1, 1, 0.75), HORIZONTAL_ALIGNMENT_CENTER)
	var r := _friends_rects(vs)
	draw_rect(r.host, Color(0.25, 0.75, 0.4, 0.9))
	_text("HOST A GAME", r.host.get_center() + Vector2(0, 11), 30, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_text("GAMES NEARBY", Vector2(vs.x / 2, vs.y * 0.53 - 14), 18, Color(1, 1, 1, 0.7), HORIZONTAL_ALIGNMENT_CENTER)
	var ips: Array = net.found_games.keys() if net else []
	if ips.is_empty():
		var dots := ".".repeat(1 + int(Time.get_ticks_msec() / 500.0) % 3)
		_text("Looking for games on this network" + dots, Vector2(vs.x / 2, vs.y * 0.53 + 34), 20,
			Color(1, 1, 1, 0.6), HORIZONTAL_ALIGNMENT_CENTER)
		var mine := Net.local_addresses()
		var where := "Not on Wi-Fi or a hotspot" if mine.is_empty() else "This phone: " + ", ".join(mine)
		_text(where, Vector2(vs.x / 2, vs.y * 0.53 + 64), 15, Color(1, 1, 1, 0.45), HORIZONTAL_ALIGNMENT_CENTER)
	for k in mini(ips.size(), 4):
		var g: Dictionary = net.found_games[ips[k]]
		var row: Rect2 = r.games[k]
		draw_rect(row, Color(1, 1, 1, 0.12))
		draw_rect(row, Color(1, 1, 1, 0.4), false, 2.0)
		_text("%s   ·   %d player%s   ·   %s" % [g.name, g.players, "" if g.players == 1 else "s", g.map],
			row.position + Vector2(18, 35), 20, WHITE)
		_text("JOIN", row.position + Vector2(row.size.x - 18, 35), 22, Color(0.5, 1.0, 0.6), HORIZONTAL_ALIGNMENT_RIGHT)
	if net and net.status != "":
		_text(net.status, Vector2(vs.x / 2, vs.y - 50), 20, Color(1.0, 0.8, 0.4), HORIZONTAL_ALIGNMENT_CENTER)
	_draw_back(r.back, "BACK")


func _draw_back(rect: Rect2, label: String) -> void:
	draw_rect(rect, Color(1, 1, 1, 0.15))
	draw_rect(rect, Color(1, 1, 1, 0.4), false, 2.0)
	_text(label, rect.get_center() + Vector2(0, 9), 24, WHITE, HORIZONTAL_ALIGNMENT_CENTER)


func _lobby_rects(vs: Vector2) -> Dictionary:
	var x := vs.x / 2 + 20
	var y := vs.y * 0.26
	return {
		"players": Rect2(Vector2(vs.x / 2 - 420, y), Vector2(400, 8 * 38 + 16)),
		"mode": Rect2(Vector2(x, y), Vector2(400, 58)),
		"map": Rect2(Vector2(x, y + 70), Vector2(400, 58)),
		"bots": Rect2(Vector2(x, y + 140), Vector2(400, 58)),
		"start": Rect2(Vector2(x, y + 222), Vector2(400, 72)),
		"leave": Rect2(Vector2(40, vs.y - 90), Vector2(200, 60)),
	}


func _lobby_input(pos: Vector2) -> void:
	var net := Net.instance
	var r := _lobby_rects(get_viewport_rect().size)
	if r.leave.has_point(pos):
		net.leave()
		_menu_page = "friends"
		net.start_scan()
		return
	if not Net.is_host():
		return
	if r.mode.has_point(pos):
		net.set_team_mode("versus" if net.team_mode == "together" else "together")
	elif r.map.has_point(pos):
		var i := Arena.MAP_ORDER.find(net.lobby_map)
		net.set_lobby_options(Arena.MAP_ORDER[(i + 1) % Arena.MAP_ORDER.size()], net.lobby_difficulty)
	elif r.bots.has_point(pos):
		net.set_lobby_options(net.lobby_map, (net.lobby_difficulty + 1) % 3)
	elif r.start.has_point(pos):
		GameSettings.save_settings()
		net.start_match(match_node.kill_target)


func _draw_lobby(vs: Vector2) -> void:
	var net := Net.instance
	var host := Net.is_host()
	_text("LOBBY", Vector2(vs.x / 2, vs.y * 0.12), 46, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	var sub := ""
	if net.connecting:
		sub = "Joining..."
	elif host:
		var mine := Net.local_addresses()
		sub = "Friends on the same Wi-Fi or hotspot will see this game" + ("" if mine.is_empty() else "  (" + ", ".join(mine) + ")")
	else:
		sub = "Waiting for the host to start..."
	_text(sub, Vector2(vs.x / 2, vs.y * 0.12 + 36), 17, Color(1, 1, 1, 0.75), HORIZONTAL_ALIGNMENT_CENTER)
	var r := _lobby_rects(vs)
	var pr: Rect2 = r.players
	draw_rect(pr, Color(1, 1, 1, 0.08))
	var y := pr.position.y + 36
	var ids: Array = net.players.keys()
	ids.sort()
	for id in ids:
		var who: String = net.players[id].name
		if id == net.my_id():
			who += "  (you)"
		_text(who, Vector2(pr.position.x + 20, y), 22, Color(1.0, 0.9, 0.5) if id == net.my_id() else WHITE)
		y += 38
	_text("%d / %d players" % [ids.size(), Net.MAX_PLAYERS], Vector2(pr.end.x - 16, pr.position.y - 10), 15,
		Color(1, 1, 1, 0.6), HORIZONTAL_ALIGNMENT_RIGHT)
	var rows := [
		[r.mode, "TEAMS", "Friends together vs bots" if net.team_mode == "together" else "Friends split into two teams"],
		[r.map, "MAP", Arena.MAPS.get(net.lobby_map, Arena.MAPS.warehouse).name],
		[r.bots, "BOTS", BotProfiles.DIFFICULTY_NAMES[clampi(net.lobby_difficulty, 0, 2)]],
	]
	for row in rows:
		var rect: Rect2 = row[0]
		draw_rect(rect, Color(1, 1, 1, 0.12 if host else 0.06))
		draw_rect(rect, Color(1, 1, 1, 0.4 if host else 0.2), false, 2.0)
		_text(row[1], rect.position + Vector2(14, 22), 13, Color(1, 1, 1, 0.6))
		_text(row[2] + ("  >" if host else ""), rect.position + Vector2(14, 48), 21, WHITE)
	if host:
		draw_rect(r.start, Color(0.25, 0.75, 0.4, 0.9))
		_text("START", r.start.get_center() + Vector2(0, 12), 34, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_draw_back(r.leave, "LEAVE")
