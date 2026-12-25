# TF2 MOBA

A 2D arena MOBA with Team Fortress 2 classes and a worn 1960s industrial look.
3 against 3, two lanes. Play alone with bots, or online with up to 5 friends.

![A match](docs/match.png)
![Class menu](docs/menu.png)

## Install and play

You need a computer with a keyboard and mouse, or an Android phone or tablet. You do not need Godot.
Download the game from the [Releases page](https://github.com/temasarkisov/tf2moba/releases/latest).

**Windows**
1. Download `TF2MOBA-windows.zip` and unzip it. Keep all files together in one folder.
2. Open `TF2MOBA.exe`.
3. If Windows shows "Windows protected your PC", click **More info**, then **Run anyway**.

**Mac**
1. Download `TF2MOBA-mac.zip` and unzip it.
2. Open the app. The Mac will block it the first time. Close that message.
3. Go to **System Settings > Privacy & Security**, scroll down, and click **Open Anyway**.

**Android** (7.0 or newer, 64-bit)
1. Download `TF2MOBA-android.apk` on the phone and open it.
2. The phone asks if this app (your browser or messenger) can install apps. Allow it, go back, and tap **Install**.
3. If Google Play Protect shows a warning, tap **More details**, then **Install anyway**.

It is the same game with touch controls. Phones and computers can play in one room.

The warnings appear because the game is not signed with a paid developer certificate.

## Play with friends

1. Everybody needs the same version of the game.
2. One person clicks **Play with friends**, then **Make a room**, and sends the code to the others.
3. The others click **Play with friends**, type or paste the code, and click **Join**.
4. Choose teams and classes. The person who made the room (the host) starts the match.

- Up to 6 people, in one team or against each other. Bots play the other heroes.
- A friend can join a running match. When somebody leaves, a bot takes over; with the same code they come back.
- The match runs on the computer of the host. When the host leaves, it ends for everybody.
- A phone can be the host too, but a computer is better: when the phone shows another app, the match stops for everybody.
- The delay is under the small map, for example `42 ms, direct`. Below about 100 ms you hardly notice it.
- A direct connection is the fastest. Then the computers know each other's internet address (IP).
- Not every network allows a direct connection. Then the messages go over a small server, and if that does not work
  either, over free public message servers. The game always uses the fastest way that works and can change it during a match.
- **It does not connect, or it is slow?** Turn your VPN off or on, or try another network. Windows may ask if the game can
  use the network: allow it. **Copy report** in the room gives a text that helps to find the problem.

## Controls

| Key | What it does |
|---|---|
| WASD | Move |
| Mouse | Aim |
| Left mouse | Main weapon |
| Right mouse, Space, E | Class abilities (shown at the bottom of the screen) |
| 1, 2 | Choose an upgrade (or click on the card) |
| Esc | Pause, change class, sound |

On a phone:

| Finger | What it does |
|---|---|
| Left thumb | Move |
| Right stick, drag | Aim and shoot. The aim helps a little when you almost hit |
| Right stick, tap or hold | Shoot at the closest enemy |
| Right stick with Sniper Rifle or bow | Hold to charge, let go to shoot. Rifle: back to the middle = no shot |
| Round buttons | Abilities. Tap, or drag to choose the direction or place. Heal Beam, Spin Up and Running Gloves: tap on, tap off |
| Tap on a card | Choose an upgrade |
| Back button | Pause |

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
| `scripts/net/` | Online play, see below. |
| `scripts/view/` | Drawing, screen info, menu, sound. `art.gd` has the colors and characters, `rig.gd` how bodies move, `ground.gd` the map materials. |

The rules do not know about graphics or the keyboard: every hero gets a small `Cmd` object each tick.
Bots, the keyboard and friends over the internet all fill in the same object.

### The phone version

There is one project for computers and phones. The rules, the bots and online play are the same files, only the controls
and the screens are different: `scripts/view/touch*.gd`. `touch.gd` decides which version runs.
To try it on a computer: `godot --path . -- --touch`.

`python3 tools/build_android.py` makes the APK. The file explains what you need for it, and why you must keep the key safe.
Before a new version, make `version/code` in `export_presets.cfg` bigger, or phones will not install the update.

### How online play works

The host runs the real match. Guests send their `Cmd` objects and get about 30 small pictures of the match per second.

| File | What is inside |
|---|---|
| `online.gd` | The room: who is there, start, leave, come back. |
| `wire.gd`, `net_line.gd` | Find each other with the room code over public message servers. Everything there is encrypted. |
| `net_link.gd` | The connection to one friend: tries all ways at the same time and uses the fastest. |
| `net_host.gd`, `seat.gd` | Host: takes the commands of the guests and sends pictures. |
| `net_guest.gd` | Guest: the own hero moves and shoots at once, without waiting for the host. |
| `lag.gd` | Host: a shot hits what the guest saw on their screen, and guests get a fair time to dodge. |
| `pack.gd` | The message format. **Change `VERSION` when you change messages, rules or numbers.** |

The small server is the same as in [Twin Beacons](https://github.com/temasarkisov/twin-beacons); its `server/` folder explains
how to make your own. Put yours into `OWN_SERVER` in `net_link.gd`, or leave it empty.

## Tests

```
python3 tests/run_all.py                               # rules, map and online play, about 1 minute, no internet needed
python3 tests/online_test.py                           # a real match with 4 games over the internet, 30 seconds
python3 tests/wire_test.py                             # connections: direct, own server, public servers, broken ones
python3 tests/balance_report.py 30                     # 30 bot matches, about 1 minute: win rate per class and item
godot --path . --script tests/capture.gd -- input      # real window with real keys and clicks, pictures go to shots/
```
`capture.gd` also knows `menu`, `end`, `boss`, `tricks`, `base`, `goals` (objectives and upgrades),
`friends` (the online screens), `motion` (several moments of one movement in one picture), `perf` (speed), or a class name.

On a Mac, the same pictures without opening a window (you can keep working):

```
python3 tests/capture_bg.py input
python3 tests/capture_bg.py touch            # the phone version with real finger events, more in tests/touch.gd
```

## Credits

A fan-made hobby project, not connected to Valve. Team Fortress 2 and its names belong to Valve.
Made with Godot 4.8. Graphics and sounds are made in code; there are no Valve files here.
Online play uses [webrtc-native](https://github.com/godotengine/webrtc-native) (licenses in `addons/webrtc_native/`).
Font: Barlow Condensed by The Barlow Project Authors (SIL Open Font License, see `fonts/OFL.txt`).
