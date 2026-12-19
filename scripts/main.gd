extends Node3D
## Sets up one match: lighting, the map, 4 v 4 soldiers, the camera and the HUD.
## In a multiplayer match (see Net) the host's settings decide the map, and soldiers played on
## other phones are puppets that follow the network.
##
## Command-line options (after "--"):
##   --autoplay        the player's soldier is a bot too (used by tests and screenshots)
##   --kills=N         change the kill target
##   --seed=N          fixed random seed
##   --touch-ui        show the touch buttons even on a computer
##   --difficulty=N    0 easy, 1 normal, 2 hard; skips the start menu
##   --map=ID          warehouse or yard

const TEAM_SIZE := 4
const BOT_NAMES := [
	["You", "Arjun", "Kabir", "Ishaan"],
	["Rex", "Viper", "Ghost", "Blaze"],
]

var arena: Arena
var match_node: Match
var player: Soldier
var controller: PlayerController
var hud: Hud
var autoplay := false
var force_touch_ui := false
var overview_camera: Camera3D
var effects: Effects
var sun: DirectionalLight3D


func _ready() -> void:
	var kills := 30
	var difficulty := -1
	GameSettings.load_settings()
	GameSettings.apply_display()
	var map_id: String = GameSettings.map_id
	var net := Net.online() and Net.instance.in_match
	for arg in OS.get_cmdline_user_args():
		if arg == "--autoplay":
			autoplay = true
		elif arg.begins_with("--kills="):
			kills = int(arg.get_slice("=", 1))
		elif arg == "--touch-ui":
			force_touch_ui = true
		elif arg.begins_with("--difficulty="):
			difficulty = clampi(int(arg.get_slice("=", 1)), 0, 2)
		elif arg.begins_with("--seed="):
			seed(int(arg.get_slice("=", 1)))
		elif arg.begins_with("--map="):
			map_id = arg.get_slice("=", 1)
	var cfg: Dictionary = Net.instance.config if net else {}
	if net:
		map_id = cfg.map
		kills = cfg.kills

	arena = Arena.new()
	arena.name = "Arena"
	add_child(arena)
	arena.build(map_id)
	_build_environment()

	effects = Effects.new()
	effects.name = "Effects"
	add_child(effects)

	match_node = Match.new()
	match_node.name = "Match"
	match_node.arena = arena
	match_node.kill_target = kills
	match_node.net_client = net and Net.is_client()
	add_child(match_node)

	var my_slot := (cfg.slots as Array).find(Net.instance.my_id()) if net else 0
	for team in 2:
		for i in TEAM_SIZE:
			var idx := team * TEAM_SIZE + i
			var s := Soldier.new()
			s.name = "%s_%d" % [Match.TEAM_NAMES[team], i]
			add_child(s)
			var peer: int = int(cfg.slots[idx]) if net else 0
			var who: String = cfg.names[idx] if net else BOT_NAMES[team][i]
			if net and idx == my_slot:
				who = "You"
			s.setup(team, who)
			if peer != 0:
				s.set_meta("human", true)
			s.grenade_thrown.connect(_on_grenade_thrown)
			s.shot_fired.connect(_on_shot)
			match_node.soldiers.append(s)
			if idx == my_slot:
				player = s
				s.set_meta("human", true)
				if not autoplay:
					continue
			elif net and (Net.is_client() or peer != 0):
				s.puppet = true     # played on another phone (or, on a joining phone, by the host)
				continue
			var brain := BotBrain.new()
			brain.name = "Brain_" + s.name
			add_child(brain)
			brain.setup(s, match_node, arena)
			match_node.brains[s] = brain

	controller = PlayerController.new()
	controller.name = "PlayerController"
	add_child(controller)
	controller.setup(player, match_node)
	if force_touch_ui:
		controller.touch_mode = true
	if autoplay:
		controller.set_physics_process(false)
		controller.set_process_input(false)

	var layer := CanvasLayer.new()
	layer.process_mode = Node.PROCESS_MODE_ALWAYS  # the settings screen works while paused
	add_child(layer)
	hud = Hud.new()
	layer.add_child(hud)
	hud.setup(controller, match_node)

	# a view over the warehouse behind the start menu
	overview_camera = Camera3D.new()
	add_child(overview_camera)
	var view: Array = arena.info.overview
	overview_camera.look_at_from_position(view[0], view[1])
	overview_camera.make_current()

	if net:
		Net.instance.scene_ready(self)    # the host starts everyone together
		return
	if autoplay and difficulty < 0:
		difficulty = 1
	if difficulty >= 0:
		start_match(difficulty)
	else:
		hud.show_menu(_load_difficulty())
		hud.start_requested.connect(start_match)
		if Net.online():
			hud.open_lobby()     # back from a match with friends


func start_match(difficulty: int) -> void:
	if not Net.online():
		_save_difficulty(difficulty)
	match_node.difficulty = difficulty
	# every bot gets its own skill and play style, reshuffled every match
	for team in 2:
		var team_bots: Array = []
		for s in match_node.soldiers:
			if s.team == team and match_node.brains.has(s):
				team_bots.append(s)
		var profiles := BotProfiles.make_team(difficulty, TEAM_SIZE)
		for i in team_bots.size():
			match_node.brains[team_bots[i]].apply_profile(profiles[i])
	if not autoplay:
		player.loadout = Weapons.sanitize(GameSettings.loadout)
	controller.camera.make_current()
	match_node.start()


## A soldier let go of a grenade: put it in the world (in multiplayer, the host does that).
func _on_grenade_thrown(s: Soldier, kind: String, pos: Vector3, vel: Vector3, fuse: float) -> void:
	if Net.online() and Net.instance.in_match:
		Net.instance.send_throw(s, kind, pos, vel, fuse)
	else:
		Grenade.spawn(self, kind, pos, vel, fuse, s)


## Shots by soldiers this phone runs are shown on the other phones.
func _on_shot(s: Soldier) -> void:
	if Net.online() and Net.instance.in_match and s.simulated_here():
		Net.instance.send_shot(s)


## Multiplayer: every phone has loaded the map, go.
func begin_net_match() -> void:
	if match_node.started:
		return
	if Net.is_host():
		Net.instance.watch_match(match_node)
		start_match(int(Net.instance.config.difficulty))
	else:
		if not autoplay:
			player.loadout = Weapons.sanitize(GameSettings.loadout)
		controller.camera.make_current()
		match_node.start()


## Host: a friend left mid-match; a bot takes over their soldier.
func net_player_left(peer_id: int) -> void:
	var idx := (Net.instance.config.slots as Array).find(peer_id)
	if idx < 0:
		return
	Net.instance.config.slots[idx] = 0
	var s: Soldier = match_node.soldiers[idx]
	s.puppet = false
	s.remove_meta("human")
	s.display_name += " (bot)"
	var brain := BotBrain.new()
	add_child(brain)
	brain.setup(s, match_node, arena)
	brain.apply_profile({"skill": 1.0, "style": BotProfiles.Style.CAREFUL})
	match_node.brains[s] = brain
	if s.alive:
		brain.on_respawn()


func _load_difficulty() -> int:
	GameSettings.load_settings()
	return GameSettings.difficulty


func _save_difficulty(difficulty: int) -> void:
	if autoplay:
		return
	GameSettings.difficulty = difficulty
	GameSettings.save_settings()


func _build_environment() -> void:
	var info: Dictionary = arena.info
	var indoor: bool = info.roof
	var env := Environment.new()
	# sky: seen through the skylights indoors, everywhere outdoors
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.32, 0.50, 0.78)
	sky_mat.sky_horizon_color = Color(0.70, 0.76, 0.84)
	sky_mat.ground_horizon_color = Color(0.55, 0.55, 0.55)
	sky_mat.ground_bottom_color = Color(0.25, 0.24, 0.22)
	sky_mat.sky_energy_multiplier = 1.6 if indoor else 1.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	if indoor:
		# indoors the light comes from the lamps, the skylights and the reflection probe
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.56, 0.56, 0.55)
		env.ambient_light_energy = 0.75
		env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	else:
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_sky_contribution = 0.8
		env.ambient_light_energy = 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	env.tonemap_white = 6.0
	# a soft bloom around lamps and sunlit patches
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_strength = 1.0
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.1
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	# dusty air: far things fade a little
	env.fog_enabled = true
	env.fog_light_color = Color(0.62, 0.58, 0.52) if indoor else Color(0.70, 0.76, 0.84)
	env.fog_density = 0.006 if indoor else 0.004
	env.fog_sky_affect = 0.0
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.05
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Arena.SUN_ROTATION
	sun.light_color = Color(1.0, 0.94, 0.84)
	sun.light_energy = info.sun_energy * (1.7 if indoor else 1.4)
	sun.shadow_enabled = GameSettings.shadows
	sun.shadow_blur = 1.5
	sun.add_to_group("sun")
	sun.directional_shadow_max_distance = 60.0
	if indoor:
		# indoors the sun only gets in through the skylights, which needs shadows:
		# with shadows off, leave the sun out and let the lamps light the room
		sun.set_meta("indoor", true)
		sun.visible = GameSettings.shadows
	add_child(sun)
