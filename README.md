# Warehouse

A close-quarters 4 v 4 team deathmatch for iPhone, set in a warehouse. Built with Godot 4.
You and 3 bots against 4 bots, offline.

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
| Left side: put your thumb down anywhere and drag to move. A light push walks, a full push runs | WASD |
| Push the stick up past its ring to sprint; let go while it's up there to **lock sprint** on, touch the stick to stop | Shift |
| Right side: drag to look around | Mouse (click to grab it, Esc to let go) |
| **FIRE** (top left by default): hold to shoot | Left click |
| **SCOPE**: aim down sights in first person: zoom, tighter shots, slower moving | Right click (hold) |
| **SWAP**: switch between the M4 rifle and the pump shotgun | X, or 1 / 2 |
| **R**: reload | R |
| **JUMP**: in front of waist-high cover you **vault** over it | Space |
| **CROUCH**: smaller target, steadier aim, slower, quieter | C |
| **PRONE**: lie down: steadiest aim, very slow, hard to hit | Z |
| **PEEK L / PEEK R**: lean out around cover; tap again to stand straight | Q / E |
| **EYE**: hold and drag to look around without turning your soldier (free look) | |

Like PUBG, your soldier always faces where the camera points: the move stick only moves you, and moving
sideways or backwards is slower than forwards. Speed builds up and slows down over a moment.

**Guns:** the M4 rifle (30 rounds) is accurate when scoped, but kicks upwards as you spray, so pull down to
stay on target; part of the kick settles back when you stop. The pump shotgun (5 shells) fires 9 pellets and
is deadly up close but weak at range. Headshots do extra damage.

**Sound matters:** footsteps get louder the faster you move (sprinting is loud, crouch-walking and prone are
nearly silent), and enemy footsteps and gunshots you can hear show up as markers around your crosshair
pointing the way they came from, like PUBG Mobile's sound visuals.

**Settings** (gear button top left, or P): gyro aiming on/off, speed and direction, touch look speed,
button layout editor, and **Movement & camera** sliders (run speed, speed-up and slow-down time, camera
distance, height, side offset and field of view) with a Reset button. Settings are saved on the phone.

Aim assist gently pulls your aim towards an enemy near the crosshair while you're aiming or shooting.
Crates 1.2 m tall can be shot over and vaulted; racks, containers and tall crates block bullets.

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
  swat_model.gd            the soldier: SWAT character, animation blending, rifle and shotgun models
  swat_pose.gd             skeleton adjustments after the animations: crouch, spine aim, hands on the gun (IK)
  controls_layout.gd       default touch button positions (PUBG-style) and custom layouts
  game_settings.gd         saved settings and the movement & camera tuning values
  weapons.gd               rifle and shotgun stats: damage, spread, recoil, reload, zoom
  sfx.gd                   sound effects and 3D sound helpers
  player_controller.gd     touch and keyboard controls, camera, gyro, aim assist
  bot_brain.gd             bot AI: roam, fight, take cover when hurt, chase, per-style behaviour
  bot_profiles.gd          skill ladders per difficulty and the four play styles
  match.gd                 scores, respawns, clock, end of match
  hud.gd                   everything drawn on screen
  los.gd, game_clock.gd    small helpers
tests/sim_test.gd          automated bot-only match
tools/screenshot.gd        saves screenshots of a bot match (needs a display)
tools/make_sounds.py       generates the sound effects in assets/sounds (python3 + numpy + scipy)
```

## What's next

1. Play-test the controls on a phone and tune them (sensitivity, aim assist, bot difficulty).
2. Real art: soldier models with animations, guns, warehouse props.
3. Offline multiplayer with friends' iPhones nearby, first over Wi-Fi or a hotspot, then without any network.

## Credits

- Soldier: **Ultimate Modular Men Pack** by Quaternius (CC0), `assets/characters/`
- Shipping containers and tanks: **City Kit (Industrial)** by Kenney (CC0), `assets/props/`
- Sound effects: generated by `tools/make_sounds.py`
