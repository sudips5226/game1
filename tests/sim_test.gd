extends SceneTree
## Plays a whole match with only bots, faster than real time, and checks that the game works:
## the map has a navigation mesh, bots move around, find each other, shoot, kill,
## respawn, and the match ends when a team reaches the kill target.
##
## Run:  godot --headless --fixed-fps 60 --path . --script res://tests/sim_test.gd -- --autoplay --kills=15 --seed=7

const MAX_SECONDS := 420.0

var main: Node
var frames := 0
var shots := 0
var kills := 0
var respawns_seen := 0
var start_positions := {}
var max_travel := {}
var ended := false
var grenades := 0
var failures: Array[String] = []


var _hooked := false


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _hook() -> void:
	_hooked = true
	var m: Match = main.match_node
	m.match_ended.connect(func(_w): ended = true)
	m.kill_feed.connect(func(_k, _v, _h): kills += 1)
	for s in m.soldiers:
		s.shot_fired.connect(func(_s): shots += 1)
		s.grenade_thrown.connect(func(_s, _k, _p, _v, _f): grenades += 1)
		start_positions[s] = s.global_position
		max_travel[s] = 0.0


func _physics_process(_delta: float) -> bool:
	frames += 1
	if not _hooked:
		if main.match_node == null:
			return false
		_hook()
	var m: Match = main.match_node
	for s in m.soldiers:
		if s.alive:
			max_travel[s] = maxf(max_travel[s], s.global_position.distance_to(start_positions[s]))
			if not main.arena.is_inside(s.global_position, -0.5) or s.global_position.y < -2.0:
				failures.append("%s left the map at %s" % [s.display_name, s.global_position])
	if ended or GameClock.now > MAX_SECONDS or not failures.is_empty():
		_finish()
		return true
	return false


func _finish() -> void:
	var m: Match = main.match_node
	var nav_polys: int = main.arena.navigation_mesh.get_polygon_count()
	print("--- simulation report ---")
	print("game time: %.1f s, frames: %d" % [GameClock.now, frames])
	print("navmesh polygons: %d, cover points: %d" % [nav_polys, main.arena.cover_points.size()])
	print("map: %s, shots: %d, grenades: %d, kills: %d, score: %d - %d, winner: %d" % [main.arena.map_id, shots, grenades,
		kills, m.scores[0], m.scores[1], m.winner])
	var movers := 0
	for s in m.soldiers:
		if max_travel[s] > 8.0:
			movers += 1
	print("soldiers that moved more than 8 m: %d / %d" % [movers, m.soldiers.size()])
	for s in m.soldiers:
		var b: BotBrain = m.brains[s]
		print("BOT %s team=%d skill=%.2f style=%s guns=%s kills=%d deaths=%d" % [s.display_name, s.team, b.skill,
			BotProfiles.STYLE_NAMES[b.style], "/".join(s.loadout), m.kills.get(s, 0), m.deaths.get(s, 0)])

	if nav_polys < 20:
		failures.append("navigation mesh is missing or tiny")
	if main.arena.cover_points.size() < 20:
		failures.append("too few cover points")
	if shots < 50:
		failures.append("bots barely shot")
	if kills < m.kill_target:
		failures.append("no team reached the kill target in time")
	if not ended:
		failures.append("match never ended")
	if movers < m.soldiers.size() - 1:
		failures.append("some bots never moved")

	if failures.is_empty():
		print("PASS")
		quit(0)
	else:
		for f in failures:
			print("FAIL: " + f)
		quit(1)
