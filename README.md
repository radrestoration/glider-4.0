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
| Fire a rubber band | SPACE | SPACE |
| Pause / go on | P | P |
| End the game (while paused) | Q | Q |
| Camera (vertical) | - | V: pan / half-speed pan / jump |
| Menu | cursor up / down, RETURN or SPACE | CRSR (SHIFT for up) or joystick, RETURN, SPACE or fire |

On the BBC the four game keys can be changed from the menu (**Controls**), and **Sound** switches between
on, fx (effects only, no room music) and off; both settings are saved on the disc with the high scores.

## Port status

The ports are test versions, entirely playable, but as yet incomplete, intended for feedback. 

Both versions play the game's own house, **The House** and its second file **The House 2**, with all
their rooms, objects, enemies, mirrors, the time bonus, game over, the high-score table (saved to disc) and
the closing animation.  The other houses in `Houses/` are not on the discs yet.

- **BBC Master 128** (`glider-bbc.dsd`, double-sided): needs a Master (shadow and sideways RAM).  Sound
  effects and the room music are the Mac's samples converted for the SN76489.  Not included: joystick,
  the height cue when the floor is out of view; the windows' lightning is a flash, without the bolts.
- **Commodore 64** (`glider-c64.d81`): runs from a 1581 or a compatible drive.  Made for NTSC machines
  (30 updates a second, as the Mac); PAL runs at 25 and its sound is slightly flat.  15 of the Mac's sounds
  fit (no music; rooms with a mirror are silent), there is no window lightning, and no height cue.
