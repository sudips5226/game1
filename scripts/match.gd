class_name Match
extends Node
## Team deathmatch rules: scores, respawns, the clock, and the end of the match.
## On a phone that joined someone else's game (net_client), the host runs these rules and this
## copy only shows what the host says happened.

signal score_changed(scores: Array)
signal kill_feed(killer: Soldier, victim: Soldier, headshot: bool)
signal match_ended(winner_team: int)   # -1 = draw
signal spawned(soldier: Soldier)

const TEAM_NAMES := ["BLUE", "ORANGE"]

var kill_target := 30
var time_limit := 300.0
var respawn_delay := 3.0

var arena: Arena
var soldiers: Array[Soldier] = []
var brains := {}                  # Soldier -> BotBrain
var scores := [0, 0]
var time_left := 0.0
var winner := -2                  # -2 = still playing
var started := false
var difficulty := 1
var kills := {}                   # Soldier -> kills this match
var deaths := {}                  # Soldier -> deaths this match
var _respawn_queue := {}          # Soldier -> time it comes back
var _spawn_index := [0, 0]
var net_client := false


func start() -> void:
	time_left = time_limit
	GameClock.now = 0.0
	started = true
	for s in soldiers:
		kills[s] = 0
		deaths[s] = 0
		s.died.connect(_on_died)
		s.shot_fired.connect(_on_shot_fired)
		if not net_client:
			_spawn(s)


func is_over() -> bool:
	return winner != -2


func respawn_time_left(s: Soldier) -> float:
	if not _respawn_queue.has(s):
		return 0.0
	return maxf(0.0, _respawn_queue[s] - GameClock.now)


func _physics_process(delta: float) -> void:
	GameClock.now += delta
	if not started or is_over():
		return
	if net_client:
		time_left = maxf(0.0, time_left - delta)   # the host keeps the real clock
		return
	time_left -= delta
	if time_left <= 0.0:
		time_left = 0.0
		_finish()
		return
	for s in _respawn_queue.keys():
		if GameClock.now >= _respawn_queue[s]:
			_respawn_queue.erase(s)
			_spawn(s)


func _on_died(victim: Soldier, killer: Soldier, headshot: bool) -> void:
	deaths[victim] = deaths.get(victim, 0) + 1
	if net_client:
		# the host already counted the score; just keep the table and the respawn countdown
		if killer and killer.team != victim.team:
			kills[killer] = kills.get(killer, 0) + 1
		kill_feed.emit(killer, victim, headshot)
		_respawn_queue[victim] = GameClock.now + respawn_delay
		return
	if killer and killer.team != victim.team:
		kills[killer] = kills.get(killer, 0) + 1
		scores[killer.team] += 1
		score_changed.emit(scores)
	kill_feed.emit(killer, victim, headshot)
	if killer and scores[killer.team] >= kill_target:
		_finish()
		return
	_respawn_queue[victim] = GameClock.now + respawn_delay


func _on_shot_fired(shooter: Soldier) -> void:
	for s in brains:
		brains[s].hear_shot(shooter)


func _spawn(s: Soldier) -> void:
	var points := arena.spawn_points(s.team)
	# use the spawn spot that is farthest from any living enemy
	var best: Vector3 = points[_spawn_index[s.team] % points.size()]
	var best_score := -INF
	for p in points:
		var nearest := INF
		for other in soldiers:
			if other.alive and other != s:
				var d := other.global_position.distance_to(p)
				if other.team == s.team:
					d += 3.0  # friends nearby are fine, just don't stack on them
				nearest = minf(nearest, d)
		var score := nearest + randf() * 0.5
		if score > best_score:
			best_score = score
			best = p
	_spawn_index[s.team] += 1
	# yaw 0 faces -z; team 0 spawns at -z so it turns around to face the enemy
	var yaw := PI if s.team == 0 else 0.0
	s.respawn(best, yaw)
	if brains.has(s):
		brains[s].on_respawn()
	spawned.emit(s)


## Joining phone: the host respawned this soldier.
func net_respawned(s: Soldier) -> void:
	_respawn_queue.erase(s)
	if brains.has(s):
		brains[s].on_respawn()


## Joining phone: the host says the match is over.
func net_end(p_winner: int, p_scores: Array) -> void:
	if is_over():
		return
	scores = p_scores
	winner = p_winner
	_respawn_queue.clear()
	match_ended.emit(winner)


func _finish() -> void:
	if scores[0] > scores[1]:
		winner = 0
	elif scores[1] > scores[0]:
		winner = 1
	else:
		winner = -1
	_respawn_queue.clear()
	match_ended.emit(winner)
