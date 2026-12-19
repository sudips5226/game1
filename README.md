# Warehouse

A close-quarters 4 v 4 team deathmatch for iPhone. Built with Godot 4.
Play against bots, or with friends on the same Wi-Fi or a phone's hotspot. No internet needed.

**Two maps:** the indoor **Warehouse** (close quarters) and the outdoor **Container Yard** (stacked
containers, longer lanes). Pick one on the start menu.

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
| **NADE**: hold to pull the pin and see the throwing arc, let go to throw | G (hold, then let go) |
| **TYPE**: choose frag, smoke or flash | B |

Like PUBG, your soldier always faces where the camera points: the move stick only moves you, and moving
sideways or backwards is slower than forwards. Speed builds up and slows down over a moment.

**Guns:** pick two on the start menu (or Settings > Loadout, used from your next spawn):

| Gun | What it's like |
|---|---|
| M4 rifle | 30 rounds, accurate when scoped, steady kick |
| AKM rifle | hits harder than the M4 but kicks a lot more, sideways too |
| SMG | very fast, accurate from the hip and on the move, weak at range |
| Bolt sniper | 5 rounds, 4x scope, two body shots or one headshot, wild without the scope |
| Pump shotgun | 9 pellets, deadly up close, weak at range |

Every gun kicks upwards as you spray, so pull down to stay on target; part of the kick settles back when
you stop. Headshots do extra damage.

**Grenades:** you get 2 frags, 1 smoke and 1 flash each life.
- **Frag:** the fuse starts when you pull the pin (3.5 s), so you can cook it; hold it too long and it goes
  off in your hand. Hurts everyone nearby who isn't behind cover, you included. No team damage.
- **Smoke:** a thick cloud for about 16 seconds. Bots can't see through it either.
- **Flash:** blinds anyone close who can see it, more if they're looking right at it.

Bots throw grenades too (frags at where they last saw you, flashes before rushing in, smoke when falling
back hurt), and run away from frags that land near them.

**Look:** soldiers are realistic: helmet, plate carrier with pouches, knee pads, gloves and boots, in
grey-green camouflage for blue and a warmer tan for orange, with detailed guns. The warehouse has a steel roof with skylights the sun shines through (you can see the dust in
the beams), hanging lamps, pallet racks loaded with wrapped goods, wooden crates and worn concrete.
Turning shadows off in Settings also turns off the sunlight indoors, which saves the most on older iPhones.

**Feel:** bullets throw sparks off metal and dust off concrete and wood and leave holes; the camera shakes
a little when you fire, get hit, or something explodes nearby.

**Sound matters:** footsteps get louder the faster you move (sprinting is loud, crouch-walking and prone are
nearly silent), and enemy footsteps and gunshots you can hear show up as markers around your crosshair
pointing the way they came from, like PUBG Mobile's sound visuals.

**Settings** (gear button top left, or P): gyro aiming on/off, speed and direction, touch look speed,
button layout editor, **Movement & camera** sliders (run speed, speed-up and slow-down time, camera
distance, height, side offset and field of view) with a Reset button, **Graphics & feel** (frame rate
30 / 60 / 120, a frame rate counter, shadows, camera shake) and **Loadout**. Settings are saved on the phone.
On an older iPhone, try turning shadows off if it doesn't run smoothly.

## Play with friends

1. Everyone joins the same Wi-Fi, or one phone turns on **Personal Hotspot** and the others join it.
   No internet is needed for the game itself.
2. One person taps **Play with friends > Host a game**. The others tap **Play with friends** and the game
   shows up under **Games nearby**; tap it to join. The first time, iPhone asks to allow finding devices on
   your local network: tap Allow.
3. The host picks the teams (**friends together vs bots**, or **split into two teams**), the map and the bot
   difficulty, and taps **Start**. Bots fill every empty spot, up to 4 v 4.

The host's phone runs the match (bots, scores, damage); everyone else's phone runs their own soldier.
If a friend leaves, a bot takes over their soldier. If the host leaves, everyone goes back to the menu.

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

- **test** (Linux): imports the project, presses every touch button (`tests/controls_test.gd`: moving,
  shooting, grenades, smoke, flash, loadouts, settings), plays four full bot-only matches on both maps
  faster than real time (`tests/sim_test.gd`), and has two copies of the game play a match together over
  the network (`tests/net_test.gd`; both must see the same final score). It fails on any script error.
- **ios** (Mac): Godot exports an Xcode project, Xcode builds it without signing, and the result is
  published as `Warehouse-unsigned.ipa`.

## Project layout

```
project.godot              engine settings (mobile renderer, landscape)
export_presets.cfg         iPhone export settings
scenes/main.tscn           the only scene; everything else is built in code
scripts/
  main.gd                  sets up a match: lights, map, 8 soldiers, camera, HUD
  arena.gd                 the maps (mirrored so both teams get the same layout), cover spots, navigation,
                           and how they look: racks, crates, roof, skylights, lamps
  looks.gd                 realistic materials (textures from tools/make_textures.py), contact shadows, sunbeams
  soldier.gd               one soldier: movement, health, guns, grenades, network puppet mode
  swat_model.gd            the soldier: realistic body, animation blending (on the SWAT skeleton), the five gun models
  body_retarget.gd         copies the SWAT skeleton's moves onto the realistic soldier body
  grenade.gd               frag, smoke and flash grenades: flight, throwing arc, explosions
  effects.gd               bullet impacts and holes, explosions, smoke clouds (pooled)
  net.gd                   playing with friends: hosting, finding games, lobby, match messages
  swat_pose.gd             skeleton adjustments after the animations: crouch, spine aim, hands on the gun (IK)
  controls_layout.gd       default touch button positions (PUBG-style) and custom layouts
  game_settings.gd         saved settings and the movement & camera tuning values
  weapons.gd               gun stats: damage, spread, recoil, reload, zoom, loadouts
  sfx.gd                   sound effects and 3D sound helpers
  player_controller.gd     touch and keyboard controls, camera, gyro, aim assist
  bot_brain.gd             bot AI: roam, fight, take cover when hurt, chase, per-style behaviour
  bot_profiles.gd          skill ladders per difficulty and the four play styles
  match.gd                 scores, respawns, clock, end of match
  hud.gd                   everything drawn on screen
  los.gd, game_clock.gd    small helpers
tests/sim_test.gd          automated bot-only match
tests/controls_test.gd     presses the touch buttons and checks what happens
tests/net_test.gd          a host and a friend play a match over the network
tools/screenshot.gd        saves screenshots of a bot match (needs a display)
tools/look_shot.gd         saves screenshots of a map from fixed spots, to compare looks (needs a display)
tools/make_textures.py     generates the surface textures in assets/textures (python3 + numpy + pillow)
tools/make_sounds.py       generates the sound effects in assets/sounds (python3 + numpy + scipy)
```

## What's next

1. Play-test on phones: the new guns, grenades and a match with friends; tune what feels off.
2. Check it runs smoothly on an iPhone 13 (turn on the frame rate counter in Graphics & feel).
3. Playing with friends with no Wi-Fi or hotspot at all (phone to phone directly).

## Credits

- Soldier body: **Microsoft Rocketbox** (Military_Male_03, MIT licence, see
  `assets/characters/soldier/LICENSE-rocketbox.txt`)
- Soldier moves: rifle animations from **Mixamo** (Adobe), kept in the private repo `game1-anims` and copied
  into `assets/anims/` by each build (Mixamo's terms don't allow sharing the raw files). Without them the
  game uses the **Ultimate Modular Men Pack** moves by Quaternius (CC0), `assets/characters/`. Either
  skeleton drives the Rocketbox body; its own mesh is hidden. `tools/moves_shot.gd` saves pictures of each move.
- Shipping containers and tanks: **City Kit (Industrial)** by Kenney (CC0), `assets/props/`
- Sound effects: generated by `tools/make_sounds.py`
- Surface textures (concrete, block, corrugated steel, paint, wood, cardboard, asphalt): generated by
  `tools/make_textures.py`
