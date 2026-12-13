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
var _menu_open := false
var _menu_choice := 1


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
	match_node.match_ended.connect(func(_w): _ended_at = GameClock.now)


func show_menu(default_difficulty: int) -> void:
	_menu_open = true
	_menu_choice = default_difficulty


func _menu_rects(vs: Vector2) -> Dictionary:
	var card := Vector2(minf(260.0, (vs.x - 120.0) / 3.0), 130.0)
	var gap := 20.0
	var total := card.x * 3 + gap * 2
	var cards: Array[Rect2] = []
	for i in 3:
		cards.append(Rect2(Vector2(vs.x / 2 - total / 2 + i * (card.x + gap), vs.y * 0.42), card))
	var play := Rect2(Vector2(vs.x / 2 - 140, vs.y * 0.42 + card.y + 40), Vector2(280, 72))
	return {"cards": cards, "play": play}


func _menu_input(event: InputEvent) -> void:
	var pos := Vector2.INF
	if event is InputEventScreenTouch and event.pressed:
		pos = event.position
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		pos = event.position
	elif event is InputEventKey and event.pressed and not event.echo:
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
	var r := _menu_rects(get_viewport_rect().size)
	for i in 3:
		if r.cards[i].has_point(pos):
			_menu_choice = i
	if r.play.has_point(pos):
		_start()


func _start() -> void:
	_menu_open = false
	start_requested.emit(_menu_choice)


func _on_hit(killed: bool, _headshot: bool) -> void:
	_hitmarker = 0.18 if killed else 0.12
	_hitmarker_kill = killed


func _on_hurt(_amount: float, _dir: Vector3) -> void:
	_damage_flash = 0.45


func _on_kill(killer: Soldier, victim: Soldier, headshot: bool) -> void:
	var killer_name := killer.display_name if killer else "?"
	var text := "%s  >  %s%s" % [killer_name, victim.display_name, "  (head)" if headshot else ""]
	var color: Color = Soldier.TEAM_COLORS[killer.team] if killer else WHITE
	_feed.push_front([text, color, KILL_FEED_TIME])
	if _feed.size() > 4:
		_feed.pop_back()
	if victim == player:
		_last_killer_name = killer_name


func _process(delta: float) -> void:
	_hitmarker = maxf(0.0, _hitmarker - delta)
	_damage_flash = maxf(0.0, _damage_flash - delta)
	for e in _feed:
		e[2] -= delta
	_feed = _feed.filter(func(e): return e[2] > 0.0)
	queue_redraw()


func _input(event: InputEvent) -> void:
	if _menu_open:
		_menu_input(event)
		get_viewport().set_input_as_handled()
		return
	if not match_node.is_over() or GameClock.now - _ended_at < 1.5:
		return
	var tapped: bool = (event is InputEventScreenTouch and event.pressed) \
		or (event is InputEventMouseButton and event.pressed) \
		or (event is InputEventKey and event.pressed)
	if tapped:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_tree().reload_current_scene()


# --- drawing ----------------------------------------------------------------

func _draw() -> void:
	var size := get_viewport_rect().size
	if _menu_open:
		_draw_menu(size)
		return
	if not match_node.started:
		return
	if _damage_flash > 0.0:
		_draw_damage_edges(size, _damage_flash / 0.45)
	if match_node.is_over():
		_draw_end_screen(size)
		return
	_draw_score(size)
	_draw_feed(size)
	if player.alive:
		_draw_crosshair(size / 2)
		_draw_health(size)
		_draw_ammo(size)
		if player.is_protected():
			_text("SPAWN PROTECTION", Vector2(size.x / 2, size.y / 2 + 70), 18, Color(0.6, 0.9, 1.0), HORIZONTAL_ALIGNMENT_CENTER)
	else:
		_draw_dead(size)
	if controller.touch_mode:
		_draw_touch_controls()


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
	var gap := 7.0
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
	if player.reloading:
		_text("RELOADING", pos, 22, Color(1.0, 0.8, 0.3))
	else:
		var col := RED if player.ammo <= 5 else WHITE
		_text("%d / %d" % [player.ammo, Soldier.MAG_SIZE], pos, 26, col)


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
	if stick.is_empty():
		var hint := Vector2(170, l.size.y - 170)
		draw_arc(hint, PlayerController.STICK_RADIUS, 0, TAU, 48, Color(1, 1, 1, 0.18), 3.0)
		_text("MOVE", hint + Vector2(0, 6), 16, Color(1, 1, 1, 0.3), HORIZONTAL_ALIGNMENT_CENTER)
	else:
		var off: Vector2 = (stick.pos - stick.origin).limit_length(PlayerController.STICK_RADIUS)
		draw_circle(stick.origin, PlayerController.STICK_RADIUS, Color(1, 1, 1, 0.12))
		draw_arc(stick.origin, PlayerController.STICK_RADIUS, 0, TAU, 48, Color(1, 1, 1, 0.35), 3.0)
		draw_circle(stick.origin + off, 34.0, Color(1, 1, 1, 0.5))
	# fire
	var firing := player.trigger_held
	draw_circle(l.fire, l.fire_r, Color(1, 0.3, 0.25, 0.55 if firing else 0.32))
	draw_arc(l.fire, l.fire_r, 0, TAU, 48, Color(1, 1, 1, 0.6), 3.0)
	_text("FIRE", l.fire + Vector2(0, 8), 22, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	# reload
	draw_circle(l.reload, l.reload_r, Color(1, 1, 1, 0.18))
	draw_arc(l.reload, l.reload_r, 0, TAU, 40, Color(1, 1, 1, 0.5), 2.0)
	_text("R", l.reload + Vector2(0, 9), 26, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	# auto-fire toggle
	var on := controller.auto_fire
	draw_circle(l.auto, l.auto_r, Color(0.3, 0.9, 0.5, 0.45) if on else Color(1, 1, 1, 0.12))
	draw_arc(l.auto, l.auto_r, 0, TAU, 40, Color(1, 1, 1, 0.5), 2.0)
	_text("AUTO", l.auto + Vector2(0, 6), 15, WHITE, HORIZONTAL_ALIGNMENT_CENTER)


func _draw_menu(vs: Vector2) -> void:
	draw_rect(Rect2(Vector2.ZERO, vs), Color(0.05, 0.06, 0.08, 0.6))
	_text("WAREHOUSE", Vector2(vs.x / 2, vs.y * 0.2), 64, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_text("4 v 4  ·  First to %d kills  ·  Offline" % match_node.kill_target, Vector2(vs.x / 2, vs.y * 0.2 + 40),
		20, Color(1, 1, 1, 0.7), HORIZONTAL_ALIGNMENT_CENTER)
	_text("Bots", Vector2(vs.x / 2, vs.y * 0.42 - 18), 20, Color(1, 1, 1, 0.7), HORIZONTAL_ALIGNMENT_CENTER)
	var r := _menu_rects(vs)
	for i in 3:
		var rect: Rect2 = r.cards[i]
		var chosen := i == _menu_choice
		draw_rect(rect, Color(0.95, 0.55, 0.15, 0.85) if chosen else Color(1, 1, 1, 0.1))
		draw_rect(rect, Color(1, 1, 1, 0.8 if chosen else 0.3), false, 2.0)
		var c := rect.get_center()
		_text(BotProfiles.DIFFICULTY_NAMES[i], Vector2(c.x, rect.position.y + 48), 30, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		_wrapped(BotProfiles.DIFFICULTY_HINTS[i], Rect2(rect.position + Vector2(12, 66), Vector2(rect.size.x - 24, 60)), 15)
	draw_rect(r.play, Color(0.25, 0.75, 0.4, 0.9))
	_text("PLAY", r.play.get_center() + Vector2(0, 12), 34, WHITE, HORIZONTAL_ALIGNMENT_CENTER)


func _wrapped(t: String, rect: Rect2, font_size: int) -> void:
	draw_multiline_string(_font, rect.position + Vector2(0, font_size), t, HORIZONTAL_ALIGNMENT_CENTER,
		rect.size.x, font_size, 3, Color(1, 1, 1, 0.85))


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
		_text("Tap to play again", Vector2(c.x, size.y - 30), 22, Color(1, 1, 1, 0.8), HORIZONTAL_ALIGNMENT_CENTER)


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
			if match_node.brains.has(s):
				var b: BotBrain = match_node.brains[s]
				info = "%s · %s" % [BotProfiles.skill_label(b.skill), BotProfiles.STYLE_NAMES[b.style]]
			var line_col := Color(1.0, 0.9, 0.5) if s == player else WHITE
			_text(who, Vector2(x, y + 8), 20, line_col)
			_text(info, Vector2(x + 110, y + 8), 15, Color(1, 1, 1, 0.65))
			_text("%d / %d" % [match_node.kills.get(s, 0), match_node.deaths.get(s, 0)], Vector2(x + col_w, y + 8), 20,
				line_col, HORIZONTAL_ALIGNMENT_RIGHT)
			y += 34
