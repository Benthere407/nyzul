# nyzul

An Ashita v4 addon for CatsEyeXI, running under VanaCore. It helps with Nyzul Isle Investigation: a map of
each floor, what the floor wants and where it is.

## What it does

- **Map**: pops up on each new floor with only the rooms that are part of it. Rooms change color as you visit them.
  Roll the mouse wheel to zoom, drag the bottom right corner to resize.
- **Time left**: at the top of the map, from the Instance Timer addon's count. Without that addon it is counted from the
  start of the run and marked with a `~`.
- **Numbered marks**: the same number on the map and in the list under it.

| Mark | What it is |
|---|---|
| Gold circle | Lamp |
| Violet circle | Enemy leader or specified enemy |
| Pink diamond | Loot NM (an NM that is not the objective) |
| Pink square | Armoury Crate |
| Gold star | Rune of Transfer. It blinks once the floor is clear. |
| Small white dot | Other enemies, on every floor. Faint: ruled out as the specified enemy. |
| Red square | Shut door |
| Blue dot | Party member |

- **List**: under the map in the same window, or in its own box (a switch in the menu). Archaic gear rule, distance and direction to each target, floors cleared and
  an estimate of your tokens.
- **Beacons**: a light on the enemy leader, the specified enemies and the lamps, in 13 styles. Pick the style, colors,
  size, height and brightness in the menu; it shows on you while you choose.
- **Specified enemy**: `/check` the white dots. The addon spots the "Impossible to gauge" one and rules out the rest.
  It checks the enemies in range for you (**on by default**, it sends a real `/check` for each). Turn it off with `/nyzul check`.
- **Archaic gears**: a cone (sight) and a ring (sound) on the floor show where each gear notices you. Orange turns red when
  you are about to be noticed.
- **Lamp type**: once a lamp is used, it says whether everyone has to touch it or all lamps are lit together. Before
  that, the lamps in view can already rule kinds out.
- **Tag and orders**: in Aht Urhgan Whitegate it gets an I.D. tag from Rytaal and the Nyzul Isle Assault orders from Sorrowful
  Sage as you pass them (**on by default**, `/nyzul tags`). It leaves both to the AutoTag addon while that is loaded.
- **Test**: a page in the menu that shows the map and the list with a made-up floor, anywhere, so you can place and size them.
- **Party callouts**: posts the floor, objective, lamp type and specified enemy to party chat. **Off by
  default.** Turn it on with `/nyzul call`; it then posts while you lead the party.
- **Two characters on one PC** share what they see, if they are in the same party and on the same floor.

The game only knows about lamps and enemies near you, so marks appear as you explore. The addon sends only three
things to the server: the callouts, the automatic `/check` and the talks to Rytaal and Sorrowful Sage. The callouts are off until you turn them on. CatsEyeXI's
[addon policy](https://new.catseyexi.com/addon-policy) wants a staff review for addons that send things, so check with them first.

## Install

1. Copy this folder to `addons/ashita/nyzul` (VanaCore).
2. In game: `/addon load nyzul`

The beacons, the gear cones and the sharing between two characters need VanaCore.

## Commands

| Command | What it does |
|---|---|
| `/nyzul` | Open or close the menu (or right click the map or the list) |
| `/nyzul box` | Show or hide the info box |
| `/nyzul map` | Show or hide the map |
| `/nyzul clear` | Clear the colors of the rooms you visited |
| `/nyzul call` | Party callouts on or off |
| `/nyzul check` | Automatic `/check` on or off |
| `/nyzul tags` | Automatic I.D. tag and orders on or off |
| `/nyzul reset` | Try Rytaal and Sorrowful Sage again after they were given up on |
| `/nyzul unstick` | Close an NPC menu you are stuck in |
| `/nyzul debug` | Debug output on or off (chat and `debug.log`) |
