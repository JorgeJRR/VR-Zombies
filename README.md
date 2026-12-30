# VR Zombies (Godot 4.7, Meta Quest 3)

Work in progress: a round-based VR zombies game in the spirit of wave survival shooters, built on top of
[VR Sandbox](https://github.com/fsminecrafter/VRsandbox) by fsminecrafter (GPL-3.0).

This fork keeps the VR player, hands, holsters, weapons, ragdolls, the sandbox lobby, survival mode
and fortress defense. The unrelated modes (city, plank, marksman, car, bank chase, flight, boxing,
SWAT, tank crew and the secret sniper mode) were removed.

## Zombies mode (Nacht)

Go through the **GAME MODES** door in the sandbox and stand on the **ZOMBIES: NACHT** pad for 4 seconds.
You start in a boarded-up room with a pistol, two magazines and 500 points.

- **Rounds**: zombies spawn outside, walk to the four windows, rip the boards off one at a time and
  climb in. Each round has more zombies with more health (150 on round 1, +100 per round up to
  round 9, then +10% per round). From round 3 some of them run, and from round 7 some sprint.
- **Points**: 10 per hit, 50 per kill, 100 for a headshot kill, 130 for a melee kill.
  Headshots do 3x damage.
- **Barricades**: stand next to a broken window, inside the room, to put the boards back one by one
  (+10 points per board, up to 50 boards a round).
- **Wall weapons**: on the south walls. Push BUY to get the weapon and its ammo on the shelf below.
  While you still have that weapon, the button sells ammo for half the price.
- **Two guns**: you carry at most two guns (shown as Guns 1/2). Buying a third one takes away the
  gun in your hand and puts the new one there.
- **Debris**: pay 750 to clear the debris in the east wall and open the second room. Its two
  windows only get zombies once it's open.
- **Windows** have an invisible barrier that stops you but not bullets or zombies, so you can shoot
  out of them but not climb out.
- **Dying** ends the game and takes you back to the sandbox, which is reset. The EXIT pad (back
  right corner) leaves at any time.

Making maps: open `scenes/nacht.tscn` in the editor. Walls and floor go under `Navigation` (static
bodies, baked into the zombie navigation when the game starts). Add windows as `Node3D`s with
`barricade_window.gd` (origin on the floor in the middle of the opening, +Z into the room, optional
`Spawn` marker child, `zone` = which area it belongs to) and wall weapons as `Node3D`s with
`wall_buy.gd` (on the wall surface, +Z into the room). Doors are `Node3D`s with `paid_door.gd` placed
under `Navigation` in the doorway (origin on the floor in the middle); `opens_zone` is the zone it
opens. Keep doorways at least 1.8 m wide so zombie paths fit through.

| Script | What it does |
| --- | --- |
| `zombies_mode.gd` | Rounds, points, spawning, repairs, entering and leaving |
| `zombie.gd` | The zombie: walk to its window, tear boards, climb in, chase and swing |
| `barricade_window.gd` | A window with boards that zombies tear off and you rebuild |
| `wall_buy.gd` | A weapon bought off the wall, then its ammo |
| `paid_door.gd` | Debris you pay to clear; opens a zone and rebakes the navigation |
| `tools/zombies_smoke_test.gd` | Plays a short game headless and checks the rules. Run: `godot --headless --path . -s res://tools/zombies_smoke_test.gd -- --pc` |

The rest of this README comes from the original project.

A VR sandbox with gesture movement, real reloading, ammo you find around the map, holsters, a bandolier, a shooting range, explosive barrels, ragdolls and a survival mode with enemies, a shop and helpers. No add-ons needed. Without a headset it runs in PC mode (keyboard and mouse).

## VR controls

| Action | How |
| --- | --- |
| Walk / run | Swing both arms like jogging: one hand up while the other goes down. Small swings do nothing; the bigger and faster you swing, the faster you go (up to a run). Moving only one hand never walks you. |
| Jump | Move both hands up quickly at the same time. |
| Grab / drop | Grip. Let go while moving your hand to throw. |
| Holster | Let go of an item at your hip (left or right) or at your chest. Grab it there to draw it. |
| Snap turn / move | Right thumbstick / left thumbstick. |
| Buttons | Push them with your hand. |

### Pistol
- **Trigger**: shoot. The slide moves back on every shot and **locks open** when the magazine is empty.
- **B / Y**: rack the slide (needed before the first shot), or release a locked slide.
- **Rack by hand**: grip the back of the slide with your other hand and pull it back.
- **A / X**: magazine release. The magazine drops out.
- **Insert a magazine**: push its top into the bottom of the grip.
- **Load a magazine**: push loose rounds into its top, one at a time.
- The number on the back shows `chamber + magazine` (red = no round in the chamber).

### Silver revolver (swing-out cylinder)
- **A / X**: swing the cylinder out / in. Flicking your wrist also snaps it shut.
- **While open**: push rounds into the chambers one by one. **B / Y** spins it, or grip it with your other hand and swipe. Point the gun up (or pull the trigger) to dump all shells.
- **Trigger** (closed): turns the cylinder and fires (double action).

### Western revolver (side loading gate, single action)
- **B / Y**: cock the hammer. It won't fire without cocking first.
- **A / X**: open / close the loading gate on the right side.
- **While the gate is open**: B / Y turns the cylinder one chamber, push a round into the chamber at the gate, trigger ejects the shell at the gate.

### Rifle (full auto)
- **Trigger**: hold to keep firing. The bolt cycles in the ejection port and locks back when empty.
- **B / Y**: rack, or grab the charging handle (top rear) with your other hand and pull it back.
- **A / X**: drop the magazine. Insert a rifle magazine from below.
- **Two hands**: grab the handguard with your other hand. The rifle then points from your main hand towards your other hand, which makes aiming much steadier.

### Pump shotgun
- **Trigger**: fires a spread of 9 pellets. The empty shell stays in the chamber until you pump.
- **Pump**: grab the pump with your other hand (this also gives two-handed aim), pull it back, then push it forward. Or press **B / Y** to pump with one hand.
- **Load**: push shells one at a time into the loading port under the gun (holds 6 + 1).

### Sawed-off double barrel
- **A / X**: break it open. Fired shells pop out by themselves. Point it up to dump unfired shells too.
- **While open**: push a shell into each barrel. Close with A / X or flick the gun upward.
- **Trigger**: fire one barrel. **B / Y**: fire both at once.

### New rifles
- **Hunting rifle**: a lighter .308 bolt-action with a 4x scope. Load a 7.62 magazine, press **B / Y** to chamber the first round, then cycle the bolt after every shot.
- **Lever repeater**: load 5.56 rounds one at a time through the top loading port (8 in the tube plus 1 chambered). Fire, then press **B / Y** to work the lever and feed the next round.
- **Flintlock**: push a musket ball into the muzzle, then ram it down: press **B / Y**, or grab the muzzle with your other hand and push the ramrod down the barrel. Press **B / Y** again to cock the hammer (this primes the pan). Pull the trigger: the pan flashes and, a split second later, the gun fires with a cloud of powder smoke. Without a rammed ball it only flashes in the pan.

### Ragdolls
- The dummies are alive: they keep themselves standing and get back up after being knocked down. Grab one and it struggles weakly while you drag it.
- A bullet to the head kills instantly. Other hits make bleeding wounds: chest hits bleed most (a hit near the heart much more), limbs least, and bigger calibers bleed faster. Blood loss weakens them until they can't stand, then they die. Bumps, grabs and blunt weapons only knock them over; knives and machetes cut.
- Hits spray blood, wounds drip, and blood pools on the floor. The reset button (or F5) brings them back.

### Wandering ragdolls
- While you're on the main map (lobby, lobby building, courtyard), up to 30 living ragdolls walk around it. They stay around the edges of the lobby, away from the gun tables. They leave when you start an activity and come back when you return.
- Dead ones disappear after 60 seconds and new ones walk in.
- Blunt weapons can kill too: a hard sledgehammer blow to the head, or a few bat hits. Body blows cause internal bleeding.
- **Fights**: when you come within about 9 m of a wandering ragdoll, it has a 50% chance to attack (once, then it waits 25 seconds). It punches you, or if a loose gun or blade is within about 5 m it grabs that in its right hand. The arm points the gun at you and fires only once the muzzle is on you. Blades and fists wind up and swing through you, and a blow lands only if the blade tip or fist actually passes through you. Dropping or losing the weapon ends the attack. Shots and punches from ragdolls hit you or other ragdolls.
- **Joel the mini**: about 1 in 5 wanderers is a smaller, deep blue "Joel the mini". When one is hurt, other minis within about 8 m join in against whoever hurt it (80% chance each), for up to 12 seconds.
- **Blue outline**: the item your empty hand would grab gets a blue outline, so you can see a gun's top, bolt or slide before you grip it. The outline covers the whole item, not just the part.
- **Disarming**: each hit on a walker's gun or blade, or on its arm, counts. After 4 hits it drops the weapon. You can also knock it out with a bare-hand punch: swing your empty hand fast into its arm or forearm.

### Puller, jetpack and back slot (GADGETS tables)
- **Puller**: aim at any loose item (gun, prop, ragdoll) and hold the trigger. A beam pulls it to just in front of the tool, where it floats until you grab it or let go.
- **Gravity gun** (purple): hold the trigger on a loose item and it floats in front of the gun. Move your hand to move it. A/X pushes it further away and B/Y pulls it closer (PC: R and F). Let go of the trigger to shove it forward.
- **Remover** (red): pull the trigger on an item and it's deleted. Pointing it at a ragdoll removes the whole ragdoll. Anything in someone's hand or holster stays.
- **Item gun** (yellow): A/X and B/Y (PC: R and F) pick what it makes from the shop list, the gadgets, the props and ragdolls. The trigger spawns one in front of the gun. The newest 40 spawned items are kept.
- **Back slot**: let go of a rifle behind your shoulder to sling it on your back; reach back and grab to take it.
- **Jetpack**: put it in the back slot, then hold **X and A** together to fly (PC: hold **J**). With the jetpack on, a single A / X press acts when you let go, so flying doesn't drop your magazines.

### Ammo
- **Calibers**: 9mm (pistol, both revolvers), 5.56 (rifle and lever repeater), 7.62 (.308 rifles), 12 gauge shells (both shotguns), and musket balls (flintlock). Rounds only fit guns and magazines of their caliber.
- **Ammo boxes** (9mm x20, 5.56 x30, 7.62 x20, 12 GA x10): hold one and press the trigger to open it. Then grip above it, or grip with your other hand while holding it, to take out one round. Musket balls are loose beside the flintlock.
- **Loose rounds and magazines** are on the tables and hidden around the map (crate stack, near the ragdoll, jump steps, range bench, by the barrels).
- The **SPAWN AMMO** button by the tables gives a pistol magazine, a rifle magazine, and a box of each caliber.

### More weapons (the ARMORY, behind the spawn)
- **Handguns**: compact pistol, machine pistol (full auto, uses SMG mags), snub-nose revolver (5 shots), magnum revolver.
- **Long guns**: SMG, battle rifle (7.62), DMR (comes with a 4x scope), sniper rifle (bolt action, comes with an 8x scope), Scout bolt-action rifle (lighter, medium-range setup with a 4x scope), hunting rifle (.308 bolt action with a 4x scope), 5.56 lever repeater, flintlock muzzleloader, and LMG (100-round box).
- **Shotguns**: auto shotgun (box magazines), full-length double barrel, riot pump shotgun.
- **Melee and throwables**: knife, machete, sledgehammer, grenades (trigger pulls the pin, it goes off 3 s after you let go).
- **Bolt action** (sniper, Scout and hunting rifle): grab the bolt knob with your other hand, lift it, pull it back (throws out the case), push it forward (loads the next round) and turn it down (locks). It only fires with the bolt locked. **B / Y** does the whole cycle, or closes a bolt you left open. With the bolt back you can also push single 7.62 rounds into the open action.
- **Two-handed guns**: grab the handguard / fore end with your other hand for steadier aim.

### Attachments
- **Muzzle**: suppressor (much quieter) and silencer (quietest). No muzzle flash.
- **Side rail** (under the barrel on pistols): laser sight, flashlight, laser + light combo. They switch on while you hold the gun.
- **Top rail**: red dot, 4x scope, 8x scope. Scopes show a real zoomed view in the lens (PC mode: right click to look through it).
- **Attach**: hold the attachment against the gun's muzzle, top rail or side rail until it clicks on. **Remove**: grab it again. PC mode: hold T with the attachment in the left hand and the gun in the right.
- The sniper rifle is just an accurate bolt-action rifle; take its scope off and put it on any gun with a top rail.
- **Bullet drop lines**: under the crosshair of every scope are short lines with distances (200, 400, 600...). They're worked out for the gun the scope is on. Put the target on the line for its distance and the bullet drops onto it. Lines without a number sit between the numbered ones.
- **Rangefinder** (side rail): shows how far away whatever the scope points at is, right beside the eyepiece. The sniper rifle comes with one; there's a spare on the GADGETS table.
- Scope lenses render at higher resolution when your head is close to the eyepiece, with a tighter near clip for nearby targets.
- **Two-handed steadying**: hold a long gun with both hands and small hand shake is smoothed out (more with a scope on), so the scope view stays calm. Big moves still follow quickly.

### Gadgets (GADGETS table, right of the armory)
- **Grappling gun**: a green dot shows where the hook will catch. Trigger fires the hook, keep holding to reel in. Let go of the trigger (or press B / Y) to let go and fly on with your speed. Reeling all the way in to a ledge pops you up over it.
- **Riot shield**: see-through, stops bullets (yours and enemies').
- **Medkit**: trigger to heal 60. Used up after that.
- These are also sold in the survival shop.

### Health and blood
Blood creeps in from the edges of your view as you lose health, and you hear a heartbeat when it's low. It heals slowly after 5 seconds without damage. Explosions (barrels, grenades) hurt you in the sandbox too; if you die there you respawn after 2 seconds.

### Bandolier
- An ammo belt that only fits your **left hip slot**, so it takes that whole slot.
- While you wear it, **5 pouches** appear across your belly. Each pouch holds a stack of loose rounds of one caliber (15 x 9mm, 10 x 5.56, 8 x 7.62, 8 shells or 8 musket balls) or one magazine.
- **Store**: let go of a round or magazine near a pouch. **Take**: grip at a pouch to pull out one round (or the magazine).
- Grab it at your left hip to take it off. Its contents stay inside.
- There's one on the ammo counter in the sandbox, and the survival shop sells them.

## Game modes (the GAME MODES hall)

Go through the **GAME MODES** door in the right (east) wall of the sandbox. The hall has a pad for each mode: Survival on one side, Fortress on the other. Stand on a pad for a few seconds. Every mode has an EXIT pad to get back.

### Fortress defense
Hold the gate against bigger and tougher zombie waves. You stand on the wall-walk above the gate with a mounted machine gun and can see the whole field. Zombies come from the red beacons at the far end (the ones in use light up and say INCOMING; more of them open up in later waves) and walk to the gate. If the gate breaks, the fortress is lost.
- **Zombie types**: normal ones get tougher every wave; fast, fragile **runners** (yellowish) show up from wave 2 and huge, slow **brutes** (dark red) that soak up bullets and smash the gate from wave 3. Headshots do triple damage.
- After a wave is cleared you get money, a little ammo and a small gate repair, and the next wave starts on its own after 25 seconds (or press START WAVE sooner). Ammo is limited: buy AMMO when you run low.
- **Aiming**: point with either hand and pull its trigger in VR, or the mouse on PC. A laser and dot show where the gun points. Press B/Y in VR (R on PC) to reload.
- **The console** on your right: START WAVE, DAMAGE, FIRE RATE, AMMO, SHOOTER (hire up to three rifle shooters), RELOAD, RESTART and EXIT. Poke a button in VR, or look at it and press E on PC. Prices and your money are on the board above it. PC keys also work: Enter starts a wave, 1–4 buy, Escape leaves.

## Reset sandbox

The **RESET SANDBOX** button (left of the RESET RAGDOLLS button, in front of the tables) puts everything back the way it was at the start: every gun, magazine, ammo box, attachment, prop and gadget returns to its spot, fresh and full; spent casings, loose rounds and spawned ammo disappear; ragdolls stand up, barrels come back, and the shooting range, steel gallery, bowling pins and basket counter reset. What you hold or have holstered goes back too, and you're healed.

## Sandbox settings

The **SANDBOX SETTINGS** panel is mounted on the west wall. Press its controls with a VR hand, or look at a button and press **E** in PC mode. Adjust Master, Music, SFX and footstep (STEPS) volume independently, cycle graphics between Performance (shadows and 3D MSAA off), Balanced (2x MSAA and standard shadows) and Quality (4x MSAA and longer shadows), toggle clouds, switch on **3D CLOUDS** (raymarched volumetric clouds, off by default because they cost more GPU time), or restore defaults. Settings save automatically on this device.

## Survival mode

Stand on the **SURVIVAL MODE** pad in the GAME MODES hall (through the door in the right wall) for 5 seconds. You're taken to an alley; whatever you hold or have holstered comes with you.

- **Spawn yard**: the area behind the sandbags. Inside it you can't be hurt, but shots fired from inside don't hurt enemies either, so step out to fight. Enemies can't enter it.
- **START LEVEL** button: starts the next level. Each level has more enemies, with more health and better aim.
- **Enemies**:
  - **Peekers** (green) pick a corner, hide, step out to fire a short burst, then duck back. Flank them and they look for new cover.
  - **Rushers** (red) run at you and punch.
  - Everyone has health; a **headshot always kills**. Dead enemies become ragdolls you can pick up.
- **Money**: $25 per kill ($30 for rushers), +$15 for a headshot, and a bonus for clearing a level ($100 + $50 x level). Clearing a level also heals you a bit.
- **Shop** (counter on the left of the yard): push a button to buy. Items appear on the table next to it. It sells every gun, magazines, ammo boxes, the bandolier, the bat, **Heal** (full health) and **Helper** (a blue NPC who follows you and shoots enemies, up to 3).
- **Health**: shown on your left wrist (VR) or top right (PC). Your view gets red edges when you're hit. Health slowly comes back after 5 seconds without damage.
- **Dying** sends you back to the sandbox. You can also leave any time on the **EXIT** pad in the yard (stand on it for 3 seconds).

## PC mode (no headset)

PC mode starts automatically when no headset is found. To force it with a headset connected, tick **Force Pc Mode** on the `Main` node, or run the game with `-- --pc`.

| Key | Action |
| --- | --- |
| WASD / Shift / Ctrl / Space | Move / run / crouch / jump |
| Mouse, left click, right click | Look, shoot / use, aim down sights |
| E / Q | Grab or drop with the right / left hand (what you look at). E also presses buttons. |
| R | A / X on the right-hand item (mag release, open cylinder, open box) |
| F | B / Y on the right-hand item (rack, cock, spin) |
| T (hold) | Load / attach: moves the left-hand item (magazine, round, attachment) into the right-hand gun (magazine into pistol or rifle, round or shell into a revolver, shotgun or magazine). With an open ammo box in the left hand, it loads rounds straight from the box. |
| V | Left-hand trigger (e.g. open an ammo box held in the left hand) |
| G / H | Throw / holster or draw |
| B / 1-5 | Store the ammo in your hand in the bandolier / take from pouch 1-5 |
| F1 / F5 / Esc | Hide help / reset ragdolls / free the mouse |

## The map

- **Front tables**: pistol and magazines (middle), ammo counter with the spawn button, revolvers and ammo boxes (right), a prop table with a bat, balls and cubes, and on the far left the rifle, pump shotgun, sawed-off and their ammo. The armory's new back row has the hunting rifle, lever repeater, flintlock and matching rounds.
- **Ragdoll** ahead of you, with a reset button. It stands until you shoot, hit or grab it.
- **Shooting range** (right side): bullseye targets that score points, five knock-down poppers with a timer and best time, and a reset button.
- **Explosive barrels** (back left) with a second ragdoll. Barrels set each other off and come back after 10 seconds.
- Jump steps (an ammo box waits on top), a crate stack and a can shelf.
- **GAME MODES hall** through the door in the right wall, with all the mode pads, and the **GADGETS** table on the right.
- **RESET SANDBOX** button in front of the tables, next to RESET RAGDOLLS.
- **Grapple park** (back left): tall pillars, a beam to swing under, a high platform and a **jump pad** that throws you onto it.
- **Steel gallery** (behind the armory): four reactive steel plates at mixed ranges with a hit counter and reset button.
- **Clouds** drift overhead; toggle them, or the heavier 3D volumetric clouds, from the SANDBOX SETTINGS wall panel.
- **Lobby building and courtyard**: through the west passage is a foyer and a hall with six rooms: quiet lounge, workshop, game room (pool table, mini hoop, darts), arcade, music room and cafe, with props you can pick up. The south entrance leads to an outdoor courtyard with trees and a fountain.
- **Explosive barrels** can be picked up and carried; they still detonate when shot or hit and respawn after a short delay.
- **Lobby music**: three tracks that crossfade, playing while you are in the lobby, the lobby building or the courtyard, and fading out during activities and while seated. The jukebox in the music room skips tracks and pauses. Adjust the level with the MUSIC controls on the settings panel.
- **Bowling lane** (left side): three balls, ten pins, a pin counter and a RESET PINS button.
- **Basketball hoop** (back right, on the wall) with a basket counter.
- A **moving target** sliding along the back of the shooting range.

## Files

| Script | What it does |
| --- | --- |
| `main.gd` | Finds the headset (OpenXR) and starts VR, or starts PC mode |
| `player.gd` | Body, arm-swing walking, jump gesture, snap turn, PC movement |
| `hand.gd` | Grabbing, throwing, buttons, haptics, working parts with the second hand |
| `desktop_controls.gd` | PC-mode controls and HUD |
| `holsters.gd`, `holster_slot.gd` | Body holsters |
| `grabbable.gd` | Base for anything you can pick up |
| `gun.gd` | Shared shooting code: pellets, full auto, recoil, two-handed aim |
| `magazine_gun.gd` | Pistol and rifle (magazine, chamber, slide / bolt, charging handle) |
| `lever_repeater.gd`, `flintlock_gun.gd` | Tube-fed repeater and single-shot muzzleloader |
| `revolver.gd` | Swing-out and loading-gate revolvers |
| `pump_shotgun.gd`, `break_action.gd` | Pump shotgun and double-barrel sawed-off |
| `cartridge.gd`, `magazine.gd`, `ammo_box.gd` | Ammo (rounds, shells, magazines, boxes) |
| `melee.gd` | Bat |
| `ragdoll.gd`, `explosive_barrel.gd`, `target.gd`, `popper.gd`, `shooting_range.gd` | World objects | 
| `survival.gd`, `combatant.gd`, `shop.gd`, `stand_pad.gd` | Survival mode: levels and money, enemy and helper AI, shop, enter / exit pads |
| `bandolier.gd`, `ammo_pouch.gd` | Bandolier and its pouches |
| `attachment.gd`, `scope_sight.gd` | Suppressors, lasers, lights, red dots and working scopes |
| `grenade.gd`, `explosion.gd` | Grenades and the shared explosion code |
| `fortress_defense.gd`, `fortress_zombie.gd`, `turret_aim.gd` | Fortress defense (zombie waves at a gate); aiming laser and dot for mounted guns |
| `sandbox_extras.gd` | GAME MODES hall and its pads, gadgets, grapple park, bowling, basketball, moving target, steel gallery |
| `sandbox_reset.gd` | The RESET SANDBOX button: remembers every item at the start and rebuilds them |
| `car_control.gd`, `car_button.gd` | Generic grip handles and push buttons (kept from the car mode; used by the settings panel, jukebox and fortress console) |
| `steel_plate.gd` | Reactive steel plates (steel gallery) |
| `tools/modes_smoke_test.gd` | Runs survival and fortress defense headless for a few seconds. Run: `godot --headless --path . -s res://tools/modes_smoke_test.gd -- --pc` |
| `grapple_gun.gd`, `riot_shield.gd`, `medkit.gd`, `rangefinder.gd` | Gadgets (their models are built in code) |
| `level_builder.gd` | Helpers for building levels in code |
| `tools/weapon_builder.gd` | Builds the new weapon, magazine and attachment scenes from simple shapes. Run: `godot --headless --path . -s res://tools/weapon_builder.gd` (overwrites those scenes) |
| `sfx.gd` | All sound effects, generated in code: layered gunshots per gun type (crack, boom, tail, echo), metal mechanics, casing clinks, footsteps, impacts |
| `cloud_dome.gd`, `sky_clouds.gdshader` | Sky with flat or volumetric drifting clouds |
| `sandbox_settings.gd` | In-world master, SFX and music controls plus graphics settings with saved preferences |
| `sandbox_architecture.gd`, `lobby_music.gd` | Lobby building (foyer, hall, six rooms, jukebox), courtyard and the lobby music playlist |
| `bolt_action.gd`, `ragdoll_part.gd` | Bolt-action rifles; ragdoll body parts that pass hits to `ragdoll.gd` |

Physics layers: 1 world, 2 player, 3 items, 4 ragdoll, 5 enemies, 6 hand poke, 7 interact (buttons), 8 helpers, 9 enemy-only barrier, 10 player-only barrier (window openings: stops the player, not bullets or zombies).

## Tuning

- **Walking**: select `Player` in `scenes/player/player.tscn`.
  - **Swing Deadzone** (0.6 m/s): how hard you must swing before you move. Raise it if you still move by accident, lower it if walking takes too much effort.
  - **Swing Full Speed** (2.6 m/s): how hard you must swing to reach top speed. Lower it to reach running speed more easily.
  - **Min / Max Walk Speed** (0.8 / 6 m/s): slowest walk and top run speed.
  - **Swing Response**: how quickly speed follows your arms.
- **Jumping**: **Jump Hand Speed** on the same node. Raise it if you jump by accident.
- **Gun position in hand**: move the `HoldPoint` node under `LeftHand` / `RightHand`.
- **Holster positions**: move the slots under `Player/Holsters`.
- **Two-handed steadying**: on any gun scene, **Steady Scoped** (5) and **Steady Unscoped** (12). Lower = steadier but heavier. Untick **Two Hand Steadying** to switch it off.
- **Grappling**: `scripts/grapple_gun.gd` (range, reel speed, pull, top speed, ledge pop) and the **Grappling** group on `Player` (steering and air drag while flying).

## Playing on PC with Steam Link (or SteamVR)

1. Install **Steam** and **SteamVR** on the PC, and the **Steam Link** app on the Quest 3 (from the Meta Store).
2. Open Steam Link on the Quest and connect to your PC. SteamVR starts on the PC.
3. Make sure SteamVR is the OpenXR runtime: SteamVR → Settings → OpenXR → **Set SteamVR as OpenXR Runtime**. (It already is on your PC.)
4. Press **Play** in Godot. The game finds the headset and starts in VR. The Godot window shows a mirror view.

If it starts in PC mode instead: start SteamVR *before* pressing Play, and check that **Force Pc Mode** on `Main` is off.

## Playing on PC with Quest Link / Air Link

Same as above, but connect with Link and set the OpenXR runtime in the Meta Quest Link app (Settings → General → OpenXR Runtime).

## Running standalone on the Quest 3

1. In the Meta Horizon phone app, turn on **Developer Mode** for the headset. Connect it with USB and allow USB debugging.
2. Godot: **Editor → Manage Export Templates** → download the templates.
3. Install OpenJDK 17 and the Android SDK, then set their paths in **Editor Settings → Export → Android**.
4. AssetLib tab → install **Godot OpenXR Vendors**, then restart the editor.
5. **Project → Install Android Build Template**.
6. **Project → Export → Add → Android**, then set: **Use Gradle Build** on, **XR Mode** OpenXR, **Enable Meta Plugin** on, architecture **arm64-v8a** only.
7. Use the **Remote Debug / one-click deploy** button (top right of the editor) to install and run it on the Quest.
