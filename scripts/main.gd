extends Node3D
## Sets up one match: lighting, the warehouse, 4 v 4 soldiers, the camera and the HUD.
##
## Command-line options (after "--"):
##   --autoplay        the player's soldier is a bot too (used by tests and screenshots)
##   --kills=N         change the kill target
##   --seed=N          fixed random seed
##   --touch-ui        show the touch buttons even on a computer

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


func _ready() -> void:
	var kills := 30
	for arg in OS.get_cmdline_user_args():
		if arg == "--autoplay":
			autoplay = true
		elif arg.begins_with("--kills="):
			kills = int(arg.get_slice("=", 1))
		elif arg == "--touch-ui":
			force_touch_ui = true
		elif arg.begins_with("--seed="):
			seed(int(arg.get_slice("=", 1)))

	_build_environment()

	arena = Arena.new()
	arena.name = "Arena"
	add_child(arena)
	arena.build()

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
			match_node.soldiers.append(s)
			if team == 0 and i == 0:
				player = s
				if not autoplay:
					continue
			var brain := BotBrain.new()
			brain.name = "Brain_" + s.name
			add_child(brain)
			# a mix of sharper and sloppier bots on both teams
			brain.setup(s, match_node, arena, [1.1, 0.95, 0.85, 1.0][i])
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
	add_child(layer)
	hud = Hud.new()
	layer.add_child(hud)
	hud.setup(controller, match_node)

	match_node.start()


func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.55, 0.62, 0.70)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.78, 0.85)
	env.ambient_light_energy = 0.5
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.light_energy = 0.9
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 60.0
	add_child(sun)
