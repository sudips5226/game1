extends Node3D
## Sets up one match: lighting, the warehouse, 4 v 4 soldiers, the camera and the HUD.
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
	add_child(match_node)

	for team in 2:
		for i in TEAM_SIZE:
			var s := Soldier.new()
			s.name = "%s_%d" % [Match.TEAM_NAMES[team], i]
			add_child(s)
			s.setup(team, BOT_NAMES[team][i])
			s.grenade_thrown.connect(_on_grenade_thrown)
			match_node.soldiers.append(s)
			if team == 0 and i == 0:
				player = s
				if not autoplay:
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

	if autoplay and difficulty < 0:
		difficulty = 1
	if difficulty >= 0:
		start_match(difficulty)
	else:
		hud.show_menu(_load_difficulty())
		hud.start_requested.connect(start_match)


func start_match(difficulty: int) -> void:
	_save_difficulty(difficulty)
	match_node.difficulty = difficulty
	# every bot gets its own skill and play style, reshuffled every match
	for team in 2:
		var team_bots: Array = []
		for s in match_node.soldiers:
			if s.team == team and match_node.brains.has(s):
				team_bots.append(s)
		var profiles := BotProfiles.make_team(difficulty, TEAM_SIZE)
		if team == 0 and not autoplay:
			profiles.pop_back()  # the player takes one slot on blue
		for i in team_bots.size():
			match_node.brains[team_bots[i]].apply_profile(profiles[i])
	if not autoplay:
		player.loadout = Weapons.sanitize(GameSettings.loadout)
	controller.camera.make_current()
	match_node.start()


## A soldier let go of a grenade: put it in the world.
func _on_grenade_thrown(s: Soldier, kind: String, pos: Vector3, vel: Vector3, fuse: float) -> void:
	Grenade.spawn(self, kind, pos, vel, fuse, s)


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
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = info.sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = info.ambient
	env.ambient_light_energy = info.ambient_energy
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.light_energy = info.sun_energy
	sun.shadow_enabled = GameSettings.shadows
	sun.add_to_group("sun")
	sun.directional_shadow_max_distance = 60.0
	add_child(sun)
