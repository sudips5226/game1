extends SceneTree
## Two copies of the game on one computer play a match together over the network:
## a host, and a friend who finds the game by searching the network and joins it.
## Both soldiers are played by bots (--autoplay).
##
## Start the host first, then the friend:
##   godot --headless --path . --script res://tests/net_test.gd -- --host --autoplay --kills=12
##   godot --headless --path . --script res://tests/net_test.gd -- --join=127.0.0.1 --autoplay
## Runs in real time (no --fixed-fps), so network timing is like on real phones.
## Each prints "FINAL <blue>-<orange>" and PASS; the build checks that both saw the same result.

const TIMEOUT_MS := 170000            # wall-clock time limit

var is_host := false
var join_ip := "127.0.0.1"
var kills := 12
var net: Net
var frames := 0
var failures: Array[String] = []
var requested_start := -1
var hooked := false
var ended := false
var end_frame := -1
var start_pos := {}
var max_travel := {}
var next_try_ms := 1000
var tries := 0
var found_by_search := false
var others: Array = []         # soldiers run by the other phone, noted when the match starts
var humans_at_start := 0


func _initialize() -> void:
	Net.verbose = true
	for arg in OS.get_cmdline_user_args():
		if arg == "--host":
			is_host = true
		elif arg.begins_with("--join="):
			join_ip = arg.get_slice("=", 1)
		elif arg.begins_with("--kills="):
			kills = int(arg.get_slice("=", 1))
	net = Net.get_or_create(self)


func _physics_process(_delta: float) -> bool:
	frames += 1
	if frames == 1:
		# networking is only ready once the scene tree is running
		if is_host:
			if not net.host():
				failures.append("couldn't host a game")
			print("hosting")
		else:
			net.start_scan()
	if not failures.is_empty() or Time.get_ticks_msec() > TIMEOUT_MS:
		return _finish()
	if is_host:
		_host_step()
	else:
		_client_step()
	var main = current_scene
	if main == null or main.get("match_node") == null or not main.match_node.started:
		return false
	if not hooked:
		hooked = true
		main.match_node.match_ended.connect(func(_w): ended = true)
		var me0: Soldier = main.player
		others = main.match_node.soldiers.filter(func(s): return s != me0 and (s.puppet or s.has_meta("human")))
		humans_at_start = main.match_node.soldiers.filter(func(s): return s.has_meta("human")).size()
		print("match started as %s on %s" % [main.player.display_name, main.arena.map_id])
	for s in main.match_node.soldiers:
		if s.alive:
			if not start_pos.has(s):
				start_pos[s] = s.global_position
				max_travel[s] = 0.0
			max_travel[s] = maxf(max_travel[s], s.global_position.distance_to(start_pos[s]))
	if ended:
		if end_frame < 0:
			end_frame = frames
		# the host waits a moment so its last messages reach the friend
		if not is_host or frames - end_frame > 180:
			return _finish()
	return false


func _host_step() -> void:
	if requested_start < 0 and net.players.size() >= 2:
		requested_start = frames
		print("friend joined: %s" % str(net.players))
	if requested_start > 0 and frames - requested_start == 30:
		net.start_match(kills)


func _client_step() -> void:
	if not net.found_games.is_empty() and not found_by_search:
		found_by_search = true
		print("found by searching: %s" % str(net.found_games.keys()))
	var now := Time.get_ticks_msec()
	if Net.online() or now < next_try_ms:
		return
	tries += 1
	if tries > 20:
		failures.append("couldn't connect to the host")
		return
	# join a game found by searching if there is one, otherwise the given address
	var ip: String = net.found_games.keys()[0] if found_by_search else join_ip
	print("joining %s (try %d, %.1f s)" % [ip, tries, now / 1000.0])
	net.join(ip)
	next_try_ms = now + 2000


func _finish() -> bool:
	var main = current_scene
	if Time.get_ticks_msec() > TIMEOUT_MS:
		failures.append("timed out after %.0f s" % (Time.get_ticks_msec() / 1000.0))
	if main == null or main.get("match_node") == null:
		failures.append("the match never started")
	else:
		var m: Match = main.match_node
		print("FINAL %d-%d" % [m.scores[0], m.scores[1]])
		if not ended:
			failures.append("the match didn't end")
		var me: Soldier = main.player
		print("me: %s team %d, kills %d, deaths %d" % [me.display_name, me.team, m.kills.get(me, 0), m.deaths.get(me, 0)])
		var moved := others.filter(func(s): return max_travel.get(s, 0.0) > 6.0)
		print("soldiers from the other phone: %d, moved more than 6 m: %d" % [others.size(), moved.size()])
		if others.is_empty() or moved.is_empty():
			failures.append("soldiers from the other phone never moved here")
		if m.kills.get(me, 0) + m.deaths.get(me, 0) == 0:
			failures.append("my soldier never killed or died")
		if humans_at_start < 2:
			failures.append("expected 2 players in the match, saw %d" % humans_at_start)
		if not is_host:
			print("found the host by searching the network: %s" % ("yes" if found_by_search else "no"))
	if failures.is_empty():
		print("PASS")
	else:
		for f in failures:
			print("FAIL: " + f)
	net.leave()
	quit(0 if failures.is_empty() else 1)
	return true
