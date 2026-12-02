# Glider 4.0

Glider 4.0 is John Calhoun's 1991 Macintosh game (published by Casady &amp; Greene): a paper glider drifts
through the rooms of a house on the air from floor vents, avoiding furniture, appliances and other hazards,
collecting clocks, batteries, rubber bands and extra gliders on the way.

The is a port to the **BBC Master 128** and the **Commodore 64**, built from
the original Pascal sources and data: the rooms, the objects and their behaviour, the scoring and the house
files come from the Mac version, and the pictures and sounds are converted from its resources.  The engine
is shared 6502 assembler (`source/core`) with a layer per machine (`source/platform/bbc`,
`source/platform/c64`).

- Original Glider 4.0 source: <https://github.com/softdorothy/Glider4> (John Calhoun, 2016)
- Licence: the original source was released under the MIT License; see [`LICENSE`](LICENSE).
- BBC Master and Commodore 64 Ports by Rad Restoration (contact@radrestoration.com)

## Screenshots

### BBC Master

<p align="center">
  <img src="screenshots/bbc-title.png" alt="BBC Master: the title screen and menu" width="30%">
  <img src="screenshots/bbc-room1.png" alt="BBC Master: the glider in room 1" width="30%">
  <img src="screenshots/bbc-room2.png" alt="BBC Master: room 2, Top of the reading list" width="30%">
</p>

### Commodore 64

<p align="center">
  <img src="screenshots/c64-title.png" alt="Commodore 64: the title screen and menu" width="30%">
  <img src="screenshots/c64-room1.png" alt="Commodore 64: the glider in room 1" width="30%">
  <img src="screenshots/c64-room2.png" alt="Commodore 64: room 2, with the time bonus" width="30%">
</p>

## Controls

| | BBC Master | Commodore 64 |
|---|---|---|
| Left / right | Z / X | Z / X, or joystick in port 2 |
| Battery boost | RETURN | RETURN |
| Fire a rubber band | SPACE | SPACE or joystick fire |
| Pause / go on | P | P |
| End the game (while paused) | Q | Q |
| Camera (vertical) | - | V: pan / half-speed pan / jump |
| Menu | cursor up / down, RETURN or SPACE | CRSR (SHIFT for up) or joystick, RETURN, SPACE or fire |

On the BBC the four game keys can be changed from the menu (**Controls**), and **Sound** switches between
on, fx (effects only, no room music) and off; both settings are saved on the disc with the high scores.
On both, **About Glider** shows the Mac's About box (on the C64 in two pages), and left alone for 10 seconds
the menu shows the Mac's tips (any key brings the menu back).

## Port status

The ports are test versions, entirely playable, but as yet incomplete, intended for feedback. 

Both show only part of a room's height, so when the floor is out of view the glider's shadow stays on the
screen's bottom edge (a trial: say if it helps or misleads).

The BBC version has every house in `Houses/` (11 houses: The House, Mad House, Glass House, Hands-off House,
House Full of Stuff, House Full of Stuff Next Door, House of Doom, House of the Rising Sun, Lumpy's Home, Usher
House and Combo House), on six double-sided discs (`glider-bbc.dsd`, `glider-bbc-2.dsd` .. `-6.dsd`).  Every disc
boots and has the whole program; **Choose house** on the title menu lists all the houses with their discs, and
asks for the right disc when you start a game or look at the high scores (each house keeps its own table).
The C64 version plays the game's own house, **The House** and its second file **The House 2** (`glider-c64.d81`),
and **House of Doom** (`glider-c64-house-of-doom.d81`: every disc is the whole game, the room files are the house's;
start it with `./run-c64.sh --house house-of-doom`).  They have all the rooms, objects, enemies, mirrors, the time
bonus, game over, the high-score table (saved to disc) and the closing animation.  The other nine houses do not fit
a C64 room file yet (its play-time memory is 4.7 KB a room, and a few rooms in each of them need more) and are
BBC only.

- **BBC Master 128** (`glider-bbc.dsd`, double-sided): needs a Master (shadow and sideways RAM).  Sound
  effects and the room music are the Mac's samples converted for the SN76489.  Not included: joystick.
- **Commodore 64** (`glider-c64.d81`): runs from a 1581 or a compatible drive.  Made for NTSC machines
  (30 updates a second, as the Mac); PAL runs at 25 and its sound is slightly flat.  The Mac's sounds and
  room music, the Time Bonus box and the window lightning are in (a window's three bolts are the same on every visit).  Rooms wipe in the Mac's direction, but over a white screen: loading leaves no room to keep the old one.
