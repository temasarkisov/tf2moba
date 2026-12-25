# TF2 MOBA

A 2D arena MOBA with Team Fortress 2 classes and a worn 1960s industrial look.
3 against 3, two lanes. You play one hero; bots play the other five.

![A match](docs/match.png)
![Class menu](docs/menu.png)

## Install and play

You need a computer with a keyboard and mouse. You do not need Godot.
Download the game from the [Releases page](https://github.com/temasarkisov/tf2moba/releases/latest).

**Windows**
1. Download `TF2MOBA-windows.zip` and unzip it.
2. Open `TF2MOBA.exe`.
3. If Windows shows "Windows protected your PC", click **More info**, then **Run anyway**.

**Mac**
1. Download `TF2MOBA-mac.zip` and unzip it.
2. Open the app. The Mac will block it the first time. Close that message.
3. Go to **System Settings > Privacy & Security**, scroll down, and click **Open Anyway**.

The warnings appear because the game is not signed with a paid developer certificate.

There is no online play yet: you play with and against bots.

## Controls

| Key | What it does |
|---|---|
| WASD | Move |
| Mouse | Aim |
| Left mouse | Main weapon |
| Right mouse, Space, E | Class abilities (shown at the bottom of the screen) |
| 1, 2 | Choose an upgrade (or click on the card) |
| Esc | Pause, change class, sound |

## Rules

- **Goal:** destroy the enemy core. It opens when both towers of one lane are gone.
- **View:** your base is always at the bottom, for both teams. The map is fully mirrored.
- **Ammo:** limited. You refill in your base, on your supply point, next to a friendly dispenser, or when your team
  clears a camp or kills the boss.
  With no ammo you can only punch.
- **Robots:** walk down each lane every 22 seconds. Towers take 65% less damage when no friendly robots are close.
- **Bushes:** hide you until you attack or an enemy comes close.
- **Overtime:** from 6:00 every wave has a giant robot. After 10:00 towers and cores get weaker.

### Levels

You get XP for robots that die near you, for kills and assists, towers and all objectives, and a little for time.
Each level (10 is the highest) gives 3.5% more health and 3% more damage and healing.
At levels 3, 6 and 9 you choose one of two upgrades. Every class has its own list.
Heroes who are behind learn faster. Levels start again in every match.

### Objectives

- **Supply points:** at the left and right end of the middle line. Stand there for 5 seconds to take one.
  It gives your team XP all the time, and ammo and health while you stand on it.
- **Robot camps:** four places between the lanes. The robots there only fight when you hurt them.
  Clear a camp for XP, ammo and health. The robots come back after 65 seconds.
- **Boss:** wakes up at 1:30 in the middle. The team that kills it gets full ammo and a giant robot in each lane.
- **Briefcase:** boss and briefcase take turns in the middle. Bring the briefcase to your base, and your team deals
  30% more damage to towers and the core for 1 minute. Everybody can see the hero who carries it.

## Classes

Each class has 2 main weapons and 2 gear items. You can mix them freely: 4 builds per class, 36 in total.

| Class | Main weapon | Gear |
|---|---|---|
| Scout | Scattergun / Force-A-Nature | Bonk! / Mad Milk |
| Soldier | Rocket Launcher / Direct Hit | Buff Banner / Gunboats |
| Pyro | Flame Thrower / Backburner | Flare Gun / Thermal Thruster |
| Demoman | Sticky Launcher / Eyelander | Grenades / Chargin' Targe |
| Heavy | Minigun / Tomislav | Sandvich / Running Gloves |
| Engineer | Shotgun / Frontier Justice | Wrench (big sentry) / Gunslinger (mini-sentry) |
| Medic | Syringe Gun / Crossbow | Medi Gun / Kritzkrieg |
| Sniper | Rifle / Huntsman | Jarate / Razorback |
| Spy | Revolver / Ambassador | Invis Watch / Dead Ringer |

## Run from the source code

Install [Godot 4.8](https://godotengine.org), then:

```
git clone https://github.com/temasarkisov/tf2moba.git
cd tf2moba
godot --headless --import     # only the first time
godot --path .
```

## Where things are

| File | What is inside |
|---|---|
| `scripts/sim/defs.gd` | All class and weapon numbers. Change balance here. |
| `scripts/sim/arena.gd` | The map, drawn as text. You edit one quarter; the rest is mirrored. |
| `scripts/sim/world.gd` | Rules of the match. No graphics here. |
| `scripts/sim/levels.gd` | XP, levels and the list of upgrades. |
| `scripts/sim/goals.gd` | Supply points, camps and the briefcase. |
| `scripts/sim/bot.gd` | How bots think. |
| `scripts/view/` | Drawing, screen info, menu, sound. `art.gd` has the colors and characters, `rig.gd` how bodies move, `ground.gd` the map materials. |

The rules do not know about graphics or the keyboard: every hero gets a small `Cmd` object each tick.
Touch controls or online play can fill in the same object later.

## Tests

```
godot --headless --script tests/sim_test.gd            # rules and map, a few seconds
python3 tests/balance_report.py 30                     # 30 bot matches, about 1 minute: win rate per class and item
godot --path . --script tests/capture.gd -- input      # real window with real keys and clicks, pictures go to shots/
```
`capture.gd` also knows `menu`, `end`, `boss`, `tricks`, `base`, `goals` (objectives and upgrades),
`motion` (several moments of one movement in one picture), `perf` (speed), or a class name.

On a Mac, the same pictures without opening a window (you can keep working):

```
python3 tests/capture_bg.py input
```

## Credits

A fan-made hobby project, not connected to Valve. Team Fortress 2 and its names belong to Valve.
Made with Godot 4.8. Graphics and sounds are made in code; there are no Valve files here.
Font: Barlow Condensed by The Barlow Project Authors (SIL Open Font License, see `fonts/OFL.txt`).
