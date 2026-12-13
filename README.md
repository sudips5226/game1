# Warehouse

A close-quarters 4 v 4 team deathmatch for iPhone, set in a warehouse. Built with Godot 4.
This is the first playable test: gray boxes instead of real art, you and 3 bots against 4 bots, offline.

**Goal of this version:** find out if moving and shooting feel good on a phone. Art, more weapons and
offline play with friends come after that.

## Bots

Bots don't all play at the same level. Every bot gets its own **skill** (aim, reaction time, turning speed)
and **play style**, reshuffled every match:

- **Rusher:** pushes into the enemy half and fights up close
- **Holder:** guards a spot and doesn't chase far
- **Flanker:** goes around the side lanes to hit you from an angle
- **Careful:** keeps its distance and falls back to cover early

The start menu's **Easy / Normal / Hard** shifts the whole mix up or down, but every difficulty still has
weaker and stronger bots. The end screen shows each bot's skill, style and kills / deaths.

## How to play

First team to 30 kills wins, or the leader when the 5-minute clock runs out. You come back 3 seconds after
dying, with a moment of spawn protection.

| Touch (iPhone) | Keyboard and mouse (computer) |
|---|---|
| Left side: put your thumb down anywhere and drag to move | WASD |
| Right side: drag to look around | Mouse (click to grab it, Esc to let go) |
| **FIRE**: hold to shoot, drag on it to aim at the same time | Left click |
| Push the move stick up past its ring: sprint (shooting stops it) | Shift |
| **JUMP** (jumping while crouched stands you up) | Space |
| **CROUCH**: tap to crouch, tap again to stand. Smaller target, steadier aim, slower | C |
| **PEEK L / PEEK R**: lean out around cover; tap again to stand straight | Q / E |
| Left **FIRE** button: shoot with your left thumb while the right one aims | |
| **R**: reload | R |
| **AUTO**: auto-fire on/off (shoots by itself when the crosshair is on an enemy) | T |

Like PUBG, your soldier always faces where the camera points: the move stick only moves you (forwards,
sideways, backwards, diagonally) and only your right thumb or the gyro turns you. If you prefer Free Fire's style,
where the soldier turns to face the way they run, set Settings > Character faces to Movement. Every button can be moved and resized in Settings > Button layout.

**Gyro aiming** is on by default: turn or tilt the phone to aim, and use your thumb for big turns.
The gear button (top left, or P on a keyboard) pauses the match and opens settings: gyro on/off, gyro speed,
gyro direction (flip it if turning the phone moves the view the wrong way), touch look speed and auto-fire.
Settings are saved on the phone.

Aim assist gently pulls your aim towards an enemy near the crosshair while you're moving, looking or shooting.
Headshots do double damage. Crates 1.2 m tall can be shot over; racks, containers and tall crates block bullets.

## Install on your iPhone (no Mac needed)

1. Open the repo's **Releases** and download the newest **Warehouse-unsigned.ipa**.
2. Install it with **Sideloadly** using your Apple ID, the same way as UnboxR.

Every push to `main` builds a new release automatically.

## Play on a computer

Install [Godot 4.4.1](https://godotengine.org/download/archive/4.4.1-stable/) (free), open this folder in it,
and press Play (F5). Handy for checking changes without sideloading.

## How the build works (`.github/workflows/build.yml`)

- **test** (Linux): imports the project and plays three full bot-only matches faster than real time
  (`tests/sim_test.gd`). It fails on any script error, if bots stop moving or fighting, or if a match never ends.
- **ios** (Mac): Godot exports an Xcode project, Xcode builds it without signing, and the result is
  published as `Warehouse-unsigned.ipa`.

## Project layout

```
project.godot              engine settings (mobile renderer, landscape)
export_presets.cfg         iPhone export settings
scenes/main.tscn           the only scene; everything else is built in code
scripts/
  main.gd                  sets up a match: lights, map, 8 soldiers, camera, HUD
  arena.gd                 the warehouse layout (mirrored so both teams get the same map), cover spots, navigation
  soldier.gd               one soldier: movement, health, rifle
  soldier_model.gd         low-poly soldier built from boxes, animated in code (walk, run, crouch, jump, reload, fall)
  controls_layout.gd       default touch button positions (PUBG-style) and custom layouts
  game_settings.gd         saved settings
  player_controller.gd     touch and keyboard controls, camera, aim assist, auto-fire
  bot_brain.gd             bot AI: roam, fight, take cover when hurt, chase, per-style behaviour
  bot_profiles.gd          skill ladders per difficulty and the four play styles
  match.gd                 scores, respawns, clock, end of match
  hud.gd                   everything drawn on screen
  los.gd, game_clock.gd    small helpers
tests/sim_test.gd          automated bot-only match
tools/screenshot.gd        saves screenshots of a bot match (needs a display)
```

## What's next

1. Play-test the controls on a phone and tune them (sensitivity, aim assist, bot difficulty).
2. Real art: soldier models with animations, guns, warehouse props.
3. Offline multiplayer with friends' iPhones nearby, first over Wi-Fi or a hotspot, then without any network.
