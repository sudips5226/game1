class_name BotProfiles
extends RefCounted
## Gives every bot its own skill level and play style, so a match feels like a lobby of
## different real players instead of 7 copies of the same bot.
##
## The difficulty setting doesn't make every bot equally good or bad: it shifts a whole
## ladder of skills up or down. On every difficulty there are weaker and stronger bots,
## and the mix is reshuffled each match.

enum Style { RUSHER, HOLDER, FLANKER, CAREFUL }

const STYLE_NAMES := ["Rusher", "Holder", "Flanker", "Careful"]
const DIFFICULTY_NAMES := ["Easy", "Normal", "Hard"]
const DIFFICULTY_HINTS := [
	"Mostly beginners, with one decent player",
	"A mix of weak, average and good players",
	"Mostly good players, with one weaker one",
]

## Skill ladders: 0.55 = beginner, 1.0 = average, 1.35 = sharp.
const LADDERS := [
	[0.55, 0.62, 0.75, 0.95],
	[0.62, 0.8, 1.0, 1.2],
	[0.8, 1.05, 1.2, 1.35],
]

const SKILL_MIN := 0.55
const SKILL_MAX := 1.35


## One profile per bot: {"skill": float, "style": Style}.
static func make_team(difficulty: int, count: int) -> Array:
	var ladder: Array = LADDERS[clampi(difficulty, 0, 2)].duplicate()
	ladder.shuffle()
	var styles := [Style.RUSHER, Style.HOLDER, Style.FLANKER, Style.CAREFUL]
	styles.shuffle()
	var team: Array = []
	for i in count:
		team.append({
			"skill": clampf(ladder[i % ladder.size()] + randf_range(-0.04, 0.04), SKILL_MIN, SKILL_MAX),
			"style": styles[i % styles.size()],
		})
	return team


## 0 = weakest, 1 = strongest, for labels and tuning.
static func skill_fraction(skill: float) -> float:
	return clampf((skill - SKILL_MIN) / (SKILL_MAX - SKILL_MIN), 0.0, 1.0)


static func skill_label(skill: float) -> String:
	var f := skill_fraction(skill)
	if f < 0.25:
		return "Beginner"
	if f < 0.55:
		return "Average"
	if f < 0.8:
		return "Good"
	return "Sharp"
