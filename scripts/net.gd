class_name Net
extends Node
## Local multiplayer over the same Wi-Fi or one phone's Personal Hotspot. No internet needed.
##
## One phone hosts and runs the real match: bots, scores, respawns, grenades and all damage.
## Friends join: each phone runs its own soldier and sends where it is and what it does 30 times
## a second; everything else on their screen follows the host. A shot is checked on the shooter's
## own phone (what you see is what you hit, which is fair on a fast local network) and the host
## applies the damage.
##
## Finding games: a joining phone asks every address on its local network, one by one (so iOS
## doesn't need the special multicast permission), and hosts answer with their game.
##
## Lives under the scene tree's root as "/root/Net" so it survives scene reloads; created the
## first time someone opens "Play with friends".

const GAME_PORT := 47810
const FIND_PORT := 47811
const MAX_PLAYERS := 8
const SEND_INTERVAL := 1.0 / 30.0
const FLOATS_PER_SOLDIER := 11
const ASK := "WAREHOUSE?"
const ANSWER := "WAREHOUSE!"

enum Mode { OFFLINE, HOST, CLIENT }

static var instance: Net
## Print connection events (used by the network test).
static var verbose := false

signal lobby_changed
signal games_changed

var mode := Mode.OFFLINE
var players := {}               # peer id -> {"name": String}
var team_mode := "together"     # "together": friends vs bots, "versus": friends on both teams
var lobby_map := "warehouse"
var lobby_difficulty := 1
var found_games := {}           # ip -> {"name": String, "players": int, "map": String, "seen": float}
var status := ""                # a message for the menu ("Host left the game", ...)
var connecting := false

## Set by the host when the match starts, read by Main: map, difficulty, kills, seed,
## slots (peer id per soldier, 0 = bot) and names.
var config := {}
var in_match := false
var main: Node = null            # the running Main scene

var _find_server: PacketPeerUDP
var _find_client: PacketPeerUDP
var _scan_queue: Array = []
var _scan_again := 0.0
var _send_left := 0.0
var _ready_peers := {}
var _waiting_since := -1.0
var _grenades := {}              # net id -> Grenade (copies on joining phones)
var _next_grenade_id := 1
var _begin_pending := false
var _clock := 0.0


static func get_or_create(tree: SceneTree) -> Net:
	if instance == null or not is_instance_valid(instance):
		instance = Net.new()
		instance.name = "Net"
		tree.root.add_child(instance)
	return instance


static func online() -> bool:
	return instance != null and is_instance_valid(instance) and instance.mode != Mode.OFFLINE


static func is_host() -> bool:
	return online() and instance.mode == Mode.HOST


static func is_client() -> bool:
	return online() and instance.mode == Mode.CLIENT


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connect_failed)
	multiplayer.server_disconnected.connect(_on_server_gone)


func my_id() -> int:
	return multiplayer.get_unique_id() if online() else 1


# --- hosting and joining ------------------------------------------------------------

func host() -> bool:
	leave()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(GAME_PORT, MAX_PLAYERS - 1)
	_log("hosting on port %d: %s" % [GAME_PORT, error_string(err)])
	if err != OK:
		status = "Couldn't start a game on this phone"
		return false
	multiplayer.multiplayer_peer = peer
	mode = Mode.HOST
	status = ""
	players = {1: {"name": "Host"}}
	lobby_map = GameSettings.map_id
	lobby_difficulty = GameSettings.difficulty
	_find_server = PacketPeerUDP.new()
	if _find_server.bind(FIND_PORT) != OK:
		_find_server = null     # friends can still join if another game's finder holds the port
	lobby_changed.emit()
	return true


func join(ip: String) -> void:
	leave()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, GAME_PORT)
	_log("joining %s: %s" % [ip, error_string(err)])
	if err != OK:
		status = "Couldn't reach that game"
		lobby_changed.emit()
		return
	multiplayer.multiplayer_peer = peer
	mode = Mode.CLIENT
	connecting = true
	status = "Joining..."
	lobby_changed.emit()


## Back to playing alone.
func leave() -> void:
	if multiplayer.multiplayer_peer and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	mode = Mode.OFFLINE
	players.clear()
	config.clear()
	in_match = false
	connecting = false
	main = null
	_begin_pending = false
	_ready_peers.clear()
	_grenades.clear()
	if _find_server:
		_find_server.close()
		_find_server = null
	Soldier.hit_reporter = Callable()
	Grenade.on_detonate = Callable()


func _log(msg: String) -> void:
	if verbose:
		print("[net %.1f] %s" % [_clock, msg])


func _on_peer_connected(id: int) -> void:
	_log("peer connected: %d" % id)
	if mode != Mode.HOST:
		return
	if in_match or players.size() >= MAX_PLAYERS:
		multiplayer.multiplayer_peer.disconnect_peer(id)   # only join from the lobby


func _on_peer_disconnected(id: int) -> void:
	_log("peer disconnected: %d" % id)
	if mode != Mode.HOST:
		return
	players.erase(id)
	_ready_peers.erase(id)
	if in_match and main:
		main.net_player_left(id)     # a bot takes over their soldier
	_send_lobby()


func _on_connected() -> void:
	_log("connected to host as %d" % multiplayer.get_unique_id())
	connecting = false
	status = ""
	_rpc_hello.rpc_id(1)


func _on_connect_failed() -> void:
	_log("connection failed")
	leave()
	status = "Couldn't connect to that game"
	lobby_changed.emit()


func _on_server_gone() -> void:
	_log("host disconnected")
	var was_playing := in_match or main != null
	leave()
	status = "The host left the game"
	lobby_changed.emit()
	if was_playing:
		get_tree().paused = false
		get_tree().change_scene_to_file("res://scenes/main.tscn")


@rpc("any_peer", "reliable")
func _rpc_hello() -> void:
	if mode != Mode.HOST:
		return
	var id := multiplayer.get_remote_sender_id()
	_log("hello from %d" % id)
	var n := 2
	var taken := players.values().map(func(p): return p.name)
	while "Player %d" % n in taken:
		n += 1
	players[id] = {"name": "Player %d" % n}
	_send_lobby()


func set_team_mode(m: String) -> void:
	team_mode = m
	_send_lobby()


func set_lobby_options(map_id: String, difficulty: int) -> void:
	lobby_map = map_id
	lobby_difficulty = difficulty
	_send_lobby()


func _send_lobby() -> void:
	if mode == Mode.HOST:
		_rpc_lobby.rpc(players, team_mode, lobby_map, lobby_difficulty)
		lobby_changed.emit()


@rpc("authority", "reliable")
func _rpc_lobby(p_players: Dictionary, p_team_mode: String, p_map: String, p_difficulty: int) -> void:
	players = p_players
	team_mode = p_team_mode
	lobby_map = p_map
	lobby_difficulty = p_difficulty
	lobby_changed.emit()


# --- starting and ending a match ---------------------------------------------------------

## Host: everyone goes into a match together.
func start_match(kills := 30) -> void:
	if mode != Mode.HOST:
		return
	var ids: Array = players.keys()
	ids.sort()
	var slots := []
	slots.resize(8)
	slots.fill(0)
	var names := ["Arjun", "Kabir", "Ishaan", "Dev", "Rex", "Viper", "Ghost", "Blaze"]
	var next_slot := [0, 0]
	for k in ids.size():
		var team := 0
		if team_mode == "versus":
			team = k % 2
		elif next_slot[0] >= 4:
			team = 1
		if next_slot[team] >= 4:
			team = 1 - team
		var idx: int = team * 4 + next_slot[team]
		next_slot[team] += 1
		slots[idx] = ids[k]
		names[idx] = players[ids[k]].name
	config = {
		"map": lobby_map,
		"difficulty": lobby_difficulty,
		"kills": kills,
		"seed": randi(),
		"slots": slots,
		"names": names,
	}
	_ready_peers.clear()
	_rpc_start.rpc(config)
	_begin_scene()


@rpc("authority", "reliable")
func _rpc_start(p_config: Dictionary) -> void:
	_log("host started the match")
	config = p_config
	_begin_scene()


func _begin_scene() -> void:
	in_match = true
	main = null
	_begin_pending = false
	_grenades.clear()
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/main.tscn")


## Main calls this once its match scene is built.
func scene_ready(p_main: Node) -> void:
	main = p_main
	if mode == Mode.CLIENT:
		Soldier.hit_reporter = _report_hit
		_rpc_scene_ready.rpc_id(1)
		if _begin_pending:
			_begin_pending = false
			main.begin_net_match()
	else:
		Grenade.on_detonate = _on_host_detonate
		_waiting_since = _clock
		_try_begin()


@rpc("any_peer", "reliable")
func _rpc_scene_ready() -> void:
	_ready_peers[multiplayer.get_remote_sender_id()] = true
	_try_begin()


## Host: start once every phone has loaded the map (or after a few seconds).
func _try_begin() -> void:
	if mode != Mode.HOST or main == null or _waiting_since < 0.0:
		return
	var all_ready := true
	for id in players:
		if id != 1 and not _ready_peers.has(id):
			all_ready = false
	if not all_ready and _clock - _waiting_since < 8.0:
		return
	_waiting_since = -1.0
	_log("everyone ready: go (%d players)" % players.size())
	_rpc_begin.rpc()
	main.begin_net_match()


@rpc("authority", "reliable")
func _rpc_begin() -> void:
	if main and is_instance_valid(main):
		main.begin_net_match()
	else:
		_begin_pending = true


## Host, after the end screen: everyone back to the lobby.
func back_to_lobby() -> void:
	if mode != Mode.HOST:
		return
	_rpc_to_lobby.rpc()
	_to_lobby()


@rpc("authority", "reliable")
func _rpc_to_lobby() -> void:
	_to_lobby()


func _to_lobby() -> void:
	in_match = false
	main = null
	_grenades.clear()
	Grenade.on_detonate = Callable()
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/main.tscn")


# --- during a match: helpers ---------------------------------------------------------

func _soldiers() -> Array:
	if main == null or not is_instance_valid(main) or main.match_node == null:
		return []
	return main.match_node.soldiers


func _index(s: Soldier) -> int:
	return _soldiers().find(s)


func _soldier(i: int) -> Soldier:
	var list := _soldiers()
	return list[i] if i >= 0 and i < list.size() else null


func _pack(s: Soldier, out: PackedFloat32Array) -> void:
	var p := s.global_position
	var v := s.velocity
	var wi := Weapons.ORDER.find(s.weapon_id())
	out.append_array(PackedFloat32Array([p.x, p.y, p.z, v.x, v.y, v.z, s.aim_yaw, s.aim_pitch,
		float(s.net_flags()), s.lean_target, float(wi * 2 + s.slot)]))


func _unpack(s: Soldier, d: PackedFloat32Array, o: int) -> void:
	var w := int(d[o + 10])
	s.apply_net_state(Vector3(d[o], d[o + 1], d[o + 2]), Vector3(d[o + 3], d[o + 4], d[o + 5]),
		d[o + 6], d[o + 7], int(d[o + 8]), d[o + 9], int(w / 2.0), w % 2)


func _process(delta: float) -> void:
	_clock += delta
	_answer_finders()
	_scan_step(delta)
	if not online() or not in_match or main == null or not is_instance_valid(main):
		return
	if mode == Mode.HOST and _waiting_since >= 0.0:
		_try_begin()
	_send_left -= delta
	if _send_left > 0.0:
		return
	_send_left = SEND_INTERVAL
	if not main.match_node.started:
		return
	if mode == Mode.HOST:
		var data := PackedFloat32Array()
		for s in _soldiers():
			_pack(s, data)
		_rpc_snapshot.rpc(main.match_node.time_left, data)
	else:
		var me: Soldier = main.player
		if me and me.alive:
			var data := PackedFloat32Array()
			_pack(me, data)
			_rpc_client_state.rpc_id(1, data)


@rpc("authority", "unreliable_ordered")
func _rpc_snapshot(time_left: float, data: PackedFloat32Array) -> void:
	if main == null or not main.match_node.started:
		return
	main.match_node.time_left = time_left
	var list := _soldiers()
	for i in list.size():
		var s: Soldier = list[i]
		var o := i * FLOATS_PER_SOLDIER
		if o + FLOATS_PER_SOLDIER > data.size():
			break
		var host_alive := int(data[o + 8]) & 128 != 0
		if host_alive and not s.alive and s.dead_seconds() > main.match_node.respawn_delay + 1.5:
			# we missed this soldier's respawn message: catch up
			s.respawn(Vector3(data[o], data[o + 1], data[o + 2]), data[o + 6])
			main.match_node.net_respawned(s)
		if s == main.player:
			continue
		if s.alive:
			_unpack(s, data, o)


@rpc("any_peer", "unreliable_ordered")
func _rpc_client_state(data: PackedFloat32Array) -> void:
	var s := _soldier(_slot_of(multiplayer.get_remote_sender_id()))
	if s and s.alive and s.puppet and data.size() >= FLOATS_PER_SOLDIER:
		_unpack(s, data, 0)


func _slot_of(peer_id: int) -> int:
	return (config.get("slots", []) as Array).find(peer_id)


# --- during a match: events from the host -------------------------------------------------

## Host: hook into the match so everything that happens goes out to the other phones.
func watch_match(m: Match) -> void:
	m.spawned.connect(func(s: Soldier): _rpc_respawn.rpc(_index(s), s.global_position, s.aim_yaw))
	m.kill_feed.connect(func(k: Soldier, v: Soldier, h: bool):
		_rpc_died.rpc(_index(v), _index(k) if k else -1, h, v.last_damage_weapon, m.scores))
	m.match_ended.connect(func(w: int): _rpc_end.rpc(w, m.scores))
	for s in m.soldiers:
		s.damaged.connect(func(amount: float, attacker: Soldier):
			_rpc_hurt.rpc(_index(s), amount, _index(attacker) if attacker else -1, s.health))


@rpc("authority", "reliable")
func _rpc_respawn(i: int, pos: Vector3, yaw: float) -> void:
	var s := _soldier(i)
	if s == null:
		return
	if s == main.player:
		s.loadout = Weapons.sanitize(GameSettings.loadout)
	s.respawn(pos, yaw)
	main.match_node.net_respawned(s)


@rpc("authority", "reliable")
func _rpc_died(victim: int, killer: int, headshot: bool, weapon: String, scores: Array) -> void:
	var v := _soldier(victim)
	var k := _soldier(killer)
	if v == null:
		return
	main.match_node.scores = scores
	main.match_node.score_changed.emit(scores)
	v.last_damage_weapon = weapon
	v.health = 0.0
	if v.alive:
		v.net_die(k, headshot)
	if k == main.player and v != main.player:
		k.hit_landed.emit(v, true, headshot)    # kill confirmed


@rpc("authority", "reliable")
func _rpc_hurt(victim: int, amount: float, attacker: int, health: float) -> void:
	var v := _soldier(victim)
	if v == null or not v.alive:
		return
	v.health = health
	v.last_hurt_time = GameClock.now
	v.damaged.emit(amount, _soldier(attacker))


@rpc("authority", "reliable")
func _rpc_end(winner: int, scores: Array) -> void:
	if main:
		main.match_node.net_end(winner, scores)


# --- shots, hits and grenades ---------------------------------------------------------------

const SURFACES := ["", "metal", "wood", "concrete", "flesh"]


## A soldier this phone runs fired: show it on the other phones.
func send_shot(s: Soldier) -> void:
	var i := _index(s)
	var surf := SURFACES.find(s.last_shot_surface)
	if mode == Mode.HOST:
		_rpc_shot.rpc(i, s.last_shot_end, s.last_shot_normal, surf)
	else:
		_rpc_shot_up.rpc_id(1, s.last_shot_end, s.last_shot_normal, surf)


@rpc("any_peer", "unreliable_ordered")
func _rpc_shot_up(end: Vector3, normal: Vector3, surf: int) -> void:
	var from := multiplayer.get_remote_sender_id()
	var i := _slot_of(from)
	var s := _soldier(i)
	if s == null:
		return
	s.remote_shot(end, normal, SURFACES[clampi(surf, 0, 4)])
	for id in multiplayer.get_peers():
		if id != from:
			_rpc_shot.rpc_id(id, i, end, normal, surf)


@rpc("authority", "unreliable_ordered")
func _rpc_shot(i: int, end: Vector3, normal: Vector3, surf: int) -> void:
	var s := _soldier(i)
	if s and s != main.player:
		s.remote_shot(end, normal, SURFACES[clampi(surf, 0, 4)])


## Joining phone: our bullet hit someone; the host decides what that does.
func _report_hit(shooter: Soldier, victim: Soldier, damage: float, headshot: bool, weapon: String) -> void:
	_rpc_hit.rpc_id(1, _index(victim), damage, headshot, weapon)


@rpc("any_peer", "reliable")
func _rpc_hit(victim: int, damage: float, headshot: bool, weapon: String) -> void:
	if mode != Mode.HOST:
		return
	var shooter := _soldier(_slot_of(multiplayer.get_remote_sender_id()))
	var v := _soldier(victim)
	if shooter == null or v == null or not shooter.alive or not v.alive or v.team == shooter.team:
		return
	if not Weapons.LIST.has(weapon):
		return
	var most := float(Weapons.stat(weapon, "damage")) * float(Weapons.stat(weapon, "head")) * int(Weapons.stat(weapon, "pellets"))
	v.take_damage(clampf(damage, 0.0, most), shooter, headshot, weapon)


## A soldier let go of a grenade.
func send_throw(s: Soldier, kind: String, pos: Vector3, vel: Vector3, fuse: float) -> void:
	if mode == Mode.HOST:
		_host_spawn_grenade(s, kind, pos, vel, fuse)
	else:
		_rpc_throw.rpc_id(1, kind, pos, vel, fuse)


@rpc("any_peer", "reliable")
func _rpc_throw(kind: String, pos: Vector3, vel: Vector3, fuse: float) -> void:
	var s := _soldier(_slot_of(multiplayer.get_remote_sender_id()))
	if s and kind in Grenade.KINDS:
		_host_spawn_grenade(s, kind, pos, vel.limit_length(Grenade.MAX_SPEED), clampf(fuse, 0.05, 4.0))


func _host_spawn_grenade(s: Soldier, kind: String, pos: Vector3, vel: Vector3, fuse: float) -> void:
	var g := Grenade.spawn(main, kind, pos, vel, fuse, s)
	g.net_id = _next_grenade_id
	_next_grenade_id += 1
	_rpc_grenade.rpc(g.net_id, _index(s), kind, pos, vel, fuse)


@rpc("authority", "reliable")
func _rpc_grenade(id: int, thrower: int, kind: String, pos: Vector3, vel: Vector3, fuse: float) -> void:
	if main == null:
		return
	_grenades[id] = Grenade.spawn(main, kind, pos, vel, fuse, _soldier(thrower), true)


func _on_host_detonate(kind: String, pos: Vector3, thrower: Soldier, id: int) -> void:
	_rpc_detonate.rpc(id, kind, pos, _index(thrower) if thrower else -1)


@rpc("authority", "reliable")
func _rpc_detonate(id: int, kind: String, pos: Vector3, thrower: int) -> void:
	if main == null:
		return
	var g = _grenades.get(id)
	_grenades.erase(id)
	if g and is_instance_valid(g):
		g.queue_free()
	Grenade.detonate(main, kind, pos, _soldier(thrower), false)


# --- finding games on the local network ----------------------------------------------------

## Start (or keep) looking for games nearby.
func start_scan() -> void:
	if _find_client == null:
		_find_client = PacketPeerUDP.new()
		_find_client.bind(0)
	_scan_queue.clear()
	_scan_again = 0.0


func stop_scan() -> void:
	if _find_client:
		_find_client.close()
		_find_client = null
	_scan_queue.clear()


## This phone's addresses on local networks (Wi-Fi, hotspot), like "192.168.1.23".
static func local_addresses() -> Array:
	var out: Array = []
	for a in IP.get_local_addresses():
		if a.count(".") != 3:
			continue
		var p := a.split(".")
		var private: bool = p[0] == "10" or (p[0] == "192" and p[1] == "168") \
			or (p[0] == "172" and int(p[1]) >= 16 and int(p[1]) <= 31)
		if private and not a.begins_with("169.254."):
			out.append(a)
	return out


func _scan_step(delta: float) -> void:
	if _find_client == null:
		return
	# answers
	while _find_client.get_available_packet_count() > 0:
		var msg := _find_client.get_packet().get_string_from_utf8()
		var ip := _find_client.get_packet_ip()
		if msg.begins_with(ANSWER):
			var parts := msg.substr(ANSWER.length()).split("|")
			found_games[ip] = {"name": parts[0] if parts.size() > 0 else "Game",
				"players": int(parts[1]) if parts.size() > 1 else 1,
				"map": parts[2] if parts.size() > 2 else "", "seen": _clock}
			games_changed.emit()
	for ip in found_games.keys():
		if _clock - found_games[ip].seen > 6.0:
			found_games.erase(ip)
			games_changed.emit()
	# questions: a few dozen addresses per frame, the whole network every couple of seconds
	if _scan_queue.is_empty():
		_scan_again -= delta
		if _scan_again > 0.0:
			return
		_scan_again = 2.0
		_scan_queue.append("127.0.0.1")
		for a in local_addresses():
			var base: String = a.substr(0, a.rfind(".") + 1)
			for n in range(1, 255):
				_scan_queue.append(base + str(n))
	var ask := ASK.to_utf8_buffer()
	for k in mini(48, _scan_queue.size()):
		var ip: String = _scan_queue.pop_front()
		_find_client.set_dest_address(ip, FIND_PORT)
		_find_client.put_packet(ask)


func _answer_finders() -> void:
	if _find_server == null or mode != Mode.HOST:
		return
	while _find_server.get_available_packet_count() > 0:
		var msg := _find_server.get_packet().get_string_from_utf8()
		var ip := _find_server.get_packet_ip()
		var port := _find_server.get_packet_port()
		if msg == ASK and not in_match:
			var answer := "%s%s's game|%d|%s" % [ANSWER, players.get(1, {"name": "Host"}).name, players.size(),
				Arena.MAPS.get(lobby_map, Arena.MAPS.warehouse).name]
			_find_server.set_dest_address(ip, port)
			_find_server.put_packet(answer.to_utf8_buffer())
