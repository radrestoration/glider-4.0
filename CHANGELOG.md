# Changelog

Glider 4.0 ports (BBC Master, Commodore 64), newest first. `make publish TAG=vX.Y.Z[-xxx]` uses the
`## vX.Y.Z[-xxx]` section below as the GitHub release notes, so add the section (heading plus text)
before publishing. Keep unreleased work under `## Unreleased`.

## Unreleased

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
