# Changelog

Glider 4.0 ports (BBC Master, Commodore 64), newest first. `make publish TAG=vX.Y.Z[-xxx]` uses the
`## vX.Y.Z[-xxx]` section below as the GitHub release notes, so add the section (heading plus text)
before publishing. Keep unreleased work under `## Unreleased`.

## Unreleased

### BBC Master 128

- The Controls screen no longer accepts P or Q: they pause and end the game, so a control on either would
  have done both.
- Every house: 11 houses (Combo House included) on six discs, each with the whole program.  "Choose house" on
  the title menu lists them with their discs; starting a game or showing the high scores asks for the house's
  disc if another one is in the drive.  Each house keeps its own high scores (in its file on the disc); the
  keys and sound settings are in a small PREFS file.
- Room changes as on the Mac: the old room stays on the screen while the next one loads, then the new one
  wipes in (right to left going forward, left to right going back, top down / bottom up on the stairs), with
  the black line at the edge.  Transport and the light switch show the new room at once; only a game's first
  room still fades in.
- The "Time Bonus = n" box over the room you leave, for half a second, instead of the message in the strip.
- The windows' lightning draws the Mac's bolts in the window panes (on, off, on), followed by the thunder; the
  screen no longer flashes.
- "About Glider" on the menu: the Mac's About box (its pictures and its icon slideshow, from the original
  resources), rearranged to fit the screen.
- The Mac's idle tips: after 10 seconds without a key the menu gives way to the Mac's black box of tips (a new
  one every 5 seconds, the balloon, copter and dart bobbing in theirs); any key brings the menu back.  Three
  tips about the Mac's menus and colour were rewritten for the BBC.

### Commodore 64

- The joystick's fire button shoots a rubber band during play, as SPACE does.
- "About Glider" on the menu: the Mac's About box in two pages (its top picture, then the icon slideshow and
  the credits).
- The Mac's idle tips after 10 seconds without a key, as on the BBC (three tips rewritten for the C64).
- Room changes wipe in the Mac's direction (16 pixels a frame), over the white screen the load leaves;
  Transport and the light switch show the new room at once.  A game's first room still fades in.
- The Mac's "Time Bonus = n" box over the room you leave, instead of the message in the strip.
- The windows' lightning: the Mac's bolts in the panes (on, off, on), then the thunder.
- All the Mac's sounds where a room can make them, the room music and the bass line, in every room (The House's
  room 30 used to be silent).
- House of Doom, on its own disc (`glider-c64-house-of-doom.d81`; `./run-c64.sh --house house-of-doom`).  The
  other nine houses stay BBC only: a few rooms in each need more play-time memory than a C64 room file has.
- Room files rearranged to make that room: the mirror keeps one pre-shifted picture instead of eight (the
  reflection is rebuilt when the glider's pixel shift changes: no slower in the flight test), the pictures,
  items, the lightning's bolts and the sounds fill the gaps round the code of the room's own modules, and the
  pixels of items still to collect (needed only while a room is built) are kept out of the play-time memory.

### Both versions

- Fixed: from about 11 minutes into a game (the tick counter passing 32,768), kettles, outlets, toasters,
  the enemies' entry and the burnt glider's fade could wait up to another 11 minutes - times are compared
  round the counter now.
- Trial: the height cue - when the floor is below the view, the glider's shadow is drawn on the screen's bottom
  edge instead of disappearing.
- Fixed: going back into a room where a power switch had been used could switch the wrong objects or hang.

## v1.0.0 - 2026-11-29

First test release, for feedback: both versions are playable all the way through, but not finished.
glider-bbc.zip holds the BBC Master disc (glider-bbc.dsd, double-sided) and run-bbc.sh for b-em;
glider-c64.zip holds the C64 disc (glider-c64.d81, for a 1581 or compatible drive) and run-c64.sh for
VICE. Both have the README (controls, status) and tools.cfg.tmpl.

### Both versions

- The game's own house, The House and The House 2: every room, object and enemy, mirrors, open
  windows, the time bonus, rubber bands, batteries, extra gliders, the burning and shredded glider.
- Game over, the high-score table with name entry (saved on the disc), and the closing animation.
- A title screen with the menu, high scores and how-to-play pages, and the Mac's idle animation.
- Pause (P), and Q while paused ends the game.

### BBC Master 128

- Sound effects and the room music: the Mac's samples converted for the SN76489, with the bass
  parts played on the noise channel.
- From the menu: Sound (on / effects only / off) and Controls (redefine the four game keys); both
  are saved on the disc with the high scores.
- The windows' lightning, as a flash with thunder.

### Commodore 64

- 15 of the Mac's sounds on the SID: losing a glider, pickups, hazards, bands, the battery tick.
- Joystick in port 2 as well as the keys; V changes how the view follows the glider up and down.

### Known issues

- Only The House and The House 2; the other houses in `Houses/` are not on the discs.
- No height cue when the floor is out of view (the shadow is then off screen).
- BBC: needs a Master 128 (shadow and sideways RAM); no joystick; the lightning has no bolts.
- C64: made for NTSC; on PAL it runs at 25 updates a second instead of 30 and the sound is slightly
  flat. No music, the remaining sounds don't fit, rooms with a mirror are silent, and there is no
  window lightning.
