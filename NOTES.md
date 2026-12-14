# Glider 4.0 -> BBC Master and C64: port notes

Upstream: softdorothy/Glider4 (MIT). Originals untouched; our work lives in tools/,
source/, Makefile, build/.

## Source layout (2026-11-20, modelled on ~/retro/ports/undead)
- `source/core/`: shared 6502 engine - game rules (logic.s, rooms.s: G-PlayActive.p /
  G-PlaySetUp.p), room build from the shared disc data, camera target, glider picture
  choice (glider.s).  `core.inc` documents the HAL contract.
- `source/platform/bbc/`: Master HAL + main program (main.s includes the core), renderer,
  disc I/O, link.cfg, make_disc.py (.dsd).
- `source/platform/c64/`: C64 prototype (main.s, platform.inc memory map, make_disc.py
  .d81/.d64, sim_test.py headless test).
- `tools/make_data.py`: platform-independent data -> build/data (BG0-9, G00-G19, FONT,
  core_data.inc).  `tools/bbc_assets.py`, `tools/c64_assets.py`: per-platform sprites and
  address tables -> build/bbc, build/c64.
- `make help` lists targets: data, bbc, bbc-disk, bbc-test, c64, c64-disk, c64-test,
  clean.  Run: ./run-bbc.sh, ./run-c64.sh [--d64].

## C64 prototype (2026-11-21; user: "8 px steps + proportional camera fine for now",
## "KERNAL LOAD only for now")
- Hires bitmap mode (320x200, 1 bpp), every cell black ink / white paper (screen RAM
  $01), so only the bitmap changes when the view moves.  Cell row 0 = status strip
  (same font), rows 1-24 = room: 192 visible lines.
- No coarse hardware scroll for a bitmap: two bitmaps (VIC bank 2 $A000, bank 3 $E000);
  when the core camera moves, the hidden one is redrawn a column per slice between
  updates, then the raster IRQ (line 252) flips $DD00/$D018 together with the sprite
  registers.  Camera = proportional (core camera.s CAM_PROPORTIONAL): the view crosses
  24 cells while the glider crosses the room, so far fewer redraws than a chasing
  camera.  8 px steps, as on the BBC.
- Glider = 4 hires hardware sprites (black + white layer, 2 wide: the glider has black
  and white pixels inside its mask), shadow = 2.  Fade = slot data AND the fade pattern.
  Sprites 6-7 free for enemies (multiplexing to design).
- Disc: KERNAL LOAD.  One 16 KB load buffer ($8800-$C7FF, over both screens - display
  off during a build): background first, then the group file over it (core change:
  ROOMBG/ROOMCOND/ROOMTILES tables in core_data.inc so the background is known first).
  So nothing is cached between rooms.  .d81 = whole house; .d64 = rooms 1-28 (one 1541
  side) for timing.  Data files have a 2-byte load address on the C64 discs.
- Memory map: platform.inc.  Program $0801-$2AD6 (1.3 KB spare below the room at $3000).
- Measured (headless sim_test, NTSC frame estimate): room build 1.0-1.15 s of CPU (plus
  disc); update ~3,000 cycles; view redraw ~4,000 cycles a column = ~160,000 (~10 frames),
  so the view lags the camera by 1-2 cells while moving; 30 updates/s held.  After a
  crash the camera pans across at 1 cell/update and the view follows in redraw steps.
- The strip shows the last room build time (load + build, CIA2 stopwatch at the NTSC
  clock) - prototype only.  VICE here has no drive ROMs (virtual drive), so real 1541
  times need real hardware.
- Open: faster redraw (speedcode, ~2x), real 1541 load times -> fast loader or not,
  enemies (sprite multiplexing / software), sound (SID), 1541 two-side layout.

## Decided (2026-11-20)
- BBC Master, Mode 4 (320x256, 1 bpp), Mac art at 1:1, no scaling.
- Camera follows the glider inside the 512x342 room; hardware scroll in 8 px / 8 line
  steps, newly exposed strips redrawn.
- Double buffered: main + shadow screen, both at &5800, flipped in the vsync event (25 fps;
  the Mac ran 30 fps, per-frame velocities kept as in the source).
- The mock-up (removed 2026-11-29) proved it: 0-3 enemies well inside 25 fps, 6 at the limit.
  User saw it running 2026-11-20: "looks very good, this is going to work"; sprites a
  little flickery (see below).

## Verified sizes (measured, not estimated)
- Clean room copy: 512 x 344 / 8 = 22,016 bytes.
- Background PICTs 200-209, PackBits: 6.6-16.4 KB each, 124 KB for all 15 PICTs.
  Every house uses 3-10 different backgrounds.
- Pre-shifted, column-trimmed sprites for every moving thing (8 shifts, copters 2):
  glider normal+turn 13.3 KB, burning 9.2, shadow 1.5, balloon 5.3, copter 2.6,
  dart 1.9, crushed/popped 4.4, toast 10.6, fish 2.1, grease 2.8, outlet sparks 3.1,
  candle flame 1.4, drip 1.4, band 0.9, ball 2.1 = 62.5 KB total
  (glider fading masks 10-23 not counted).
- So room + all sprites (84.5 KB) does not fit in 64 KB sideways RAM.

## Memory plan (proposal)
- Banks 4 + 5 (first 5.5 KB): clean room copy, as in the mock-up.
- Resident, unshifted masked art for every sprite (about 1/8 of the shifted size).
- Per-room sprite cache: on room entry, pre-shift only what this room uses (glider,
  shadow, plus that room's enemies/animated objects) into the rest of banks 5-7.
  Glider + shadow alone are 14.8 KB; a typical room adds a few KB.
- Room build at entry: load the background PICT (PackBits) into spare shadow RAM, unpack
  its 8 columns in tileOrder into the room copy, draw the static objects from the
  unshifted art with a shifting blitter, draw table/shelf/cabinet/window/mirror with
  code, as DrawTable etc. do in G-PlayUtils.p.
- Disc: .dsd (400 KB) - all 15 PICTs (124 KB) + houses (13.8 KB each) fit easily.

## Sprite flicker (open)
Seen by the user in the mock-up. The double buffer, the ACCCON read-modify-write (sei/cli
around the X bit) and the PENDING wait all look correct, so it is probably not tearing.
Candidates to check, in order:
1. Updates over 624 lines -> 3 vsyncs instead of 2 -> uneven motion (watch the 2nd stats
   digit: 2/3 alternating).
2. Camera steps of 8 px while the glider moves 5 px: the glider's screen position jumps
   by -3 or +13 px when the camera moves - reads as jitter.
3. 25 fps of high-contrast 1 bpp sprites.
To find out which: ask the user whether it happens with 0 enemies and the autopilot off.

## Milestones
1. Room engine: house file + background + static objects composed at runtime (real
   furniture drawing code), room exits left/right/stairs, crash on furniture/floor,
   vents/fans/ducts, the headline (room name, score, bands, battery).
2. Pickups and hazards: clocks, paper, battery, bands (firing), candles, outlets,
   grease, drips, toaster, ball, fish, tea kettle, shredder, lights/switches/dark rooms.
3. Enemies by room (animateKind/Number/Delay), scoring, lives, game over, high scores.
4. Title/menus, house selection, sound (SN76489 effects from the .glide samples by ear).

## Camera follow, both ports (user 2026-11-21 "more aggressive", done 2026-11-22; replaced 2026-11-26)
2026-11-26 (user: "once you pass about the half way mark (maybe 3/5ths) going down, we should bounce to
the bottom, and likewise going up, so we can see obstacles as they come"): core camera.s CAMVERT, both
ports.  The camera stays put until the glider, moving down (LIFT > 0), passes 3/5 of the window; then it
heads (CAMTY) as far down as it goes while the glider stays CAM_MARGIN (16) lines below the window's top -
the floor on the BBC (the room is only 96 lines taller than its 248-line window), on the C64 (192 lines,
152 to go) as far as that allows, and the next trigger takes it the rest of the way.  Moving up past 3/5
of the way up: likewise towards the ceiling.  Within 8 lines of an edge it moves whatever the glider does.
After a room change (CAMSNAP): looking down.  Pans one cell (8 lines) per update as before (a full
"bounce" on the BBC = 12 updates, ~0.5 s).  The C64's proportional vertical camera is gone (horizontal
stays proportional); the C64 now redraws only when a trigger moves the camera.
C64 after the user's first look ("very jumpy vertically, doesn't seem to have this feature working"): the
1-cell-per-update pan showed as 3-4 uneven jumps (each full redraw flips to wherever the camera was when it
started) - now CAM_VJUMP (C64 platform.inc): the camera goes straight to its target, one redraw, the view
arrives ~4 updates after the trigger.  And after a crash the new glider faded in off the screen for ~20
updates (the fade's sprite work left one redraw slice per update): LOOP now runs 8 slices after each update
while MODE = fading in (view back in 4 updates).  BBC: kept the pan (user: "good, what I had in mind").
Test: tools/camera_model.py camera_test (fall, rise, fast fall / rise; CAMTY / CAMY every update against
the model, glider kept in the window) in both sim_tests; `ONLY=camera` runs just that.
BBC memory for it: two erase-list arrays (EL_YH, EL_IMG) moved from main RAM (BSS2) to the language
workspace (.bss &0400-&07FF): main RAM 23 bytes free, workspace 33.
Earlier (2026-11-22): the glider was held CAM_TOPMARGIN (72) lines below the window's top.

## Status strip (2026-11-20, user: "reduce to 8 or 10 pixels, custom font")
- One 8-line cell row at the top of the window (STRIP_LINES = 8), redrawn when the
  camera moves or the text changes; sprites are clipped below it.  8 rather than 10 so
  it stays cell-aligned with the hardware scroll.
- Own proportional font, tools/font.py (drawn for the port, not the Mac's Chicago, which
  DrawHeadline uses, nor the BBC ROM font): caps/digits 6 px, x-height 4, 1-px
  descenders, widths 1-5.  build/data/FONT (864 bytes) is shared by all ports; the BBC
  *SRLOADs it into bank 5 at &A400 from !BOOT.  Text: room name at x 4, "Room n" at
  216, "Gliders n" at 268 (rooms.s MAKESTRIP).
- sim_test checks the strip pixel for pixel against font.draw.

## Milestone 1 status (2026-11-20)
`make bbc-test` (source/platform/bbc/sim_test.py, headless): all 40 room builds of The
House equal render_room.compose byte for byte; a 600-update flight holding right
(rooms 1-2, five crashes, game over -> restart) matches the Mac-art model pixel for
pixel outside the status strip.  Not run on b-em / hardware yet.
Room build: 0.52-0.62 s of 6502 time (was 1.2-1.5 s), plus disc.  Background: 8 rows
unpacked to BGROWS (&7E00, main screen - the shadow screen is shown while loading), then
8 bytes per room column (BG_SC, 0.22 s, the biggest part now).  Overlay decoder writes
whole PackBits segments (XOR reads (DP-2),y): needs 2 zero bytes before every column,
hence the guards at &8000-&8001 of banks 4/5 and columns from &8002.
Disc: group files (<= &2800) stay cached at &3000-&57FF, so rooms 2n+1 <-> 2n+2 load
nothing; backgrounds were already cached in bank 7.  Disc time itself not measured
(needs real hardware / b-em).  Fade drawn with the 8x8 pattern: one pixel of
Mac fade mask 11 differs.  Not in yet: Mac's scrolling room transition, sound,
everything in milestones 2-4.

## Milestone 2 status (2026-11-22; user: "get all the code in, testing much later")
In (core, shared): pickups (clock, paper, battery, bands, extra glider, trick), switches
(light, air), the cycle objects (candle, outlet, grease, drip, toast, ball, fish, tea:
source/core/cycles.s, MoveCycleObs) with burn / zap / spill / slide / steam / toggle /
shred, scoring (roomScore, odometer, time bonus), room state, battery boost.
BBC far code: FARCODE + FARBSS in bank 5 (&A784-&B8C3), via FARJSR / FARCALL / NEARCALL.
BBC cycle object drawing (new, NOT TESTED yet):
- tools/bbc_assets.py pre-shifts each room's cycle pictures for where they sit (they
  never move sideways) and appends them to BBC copies of the group files
  (build/bbc/Gnn, used by make_disc.py and sim_test.py) as a chunk list; the cycle
  block's bytes 1-2 point at it.  Biggest set in The House: 1,360 bytes.
- HAL_ROOMREADY copies the chunks into the cache: bank 5 &BA00 (CBASE per slot, CHDR
  4 bytes per image, max 48), pictures there from &BAD0 and in bank 4 &B5C2-&BFFF.
- Renderer: images $80+n come from the cache (no shift added); DRAWALL draws DR_* before
  the shadow; the toast is clipped to CLT..CLB (VCLIP); erase lists 16 per buffer;
  HAL_REFRESH merges a second pending rect (union) instead of redrawing everything.
- Burning glider (glideRct 24-27, 8 shifts, 9.7 KB, build/bbc/BURN): loaded at boot
  into the Master's shadow RAM &3000-&57FF (unused - only &5800+ is the shadow screen),
  via a bank 4 bounce page (LOADBURN); each frame the picture is copied to BURNBUF (bank 5
  &A240) under ACCCON X (BURNFETCH), erased as a full 7 x 36 box.
- Shredded glider: one shift per shredder (x fixed), so it is in the room cache
  (SHREDI by shift); drawn SHREDH - 36 lines up, clipped at GY (as the Mac's bottom slice).
- Rubber bands (core FireBand / HandleBand, FARCODE2; no enemies to hit until milestone
  3): a band moves 16 px a pass, so its shift is fixed per flight - BANDMAKE shifts the
  three bandRct frames (unshifted in bank 6, BANDSRC) into BANDBUF (bank 5 &A042) when
  the shift changes; they are cache images 0-2.
- Floating score (FloatTheScore, all five pickups): the Mac's B&W path draws the number
  in font 201 with patBic (white halo) then font 200 with patOr (black); font 201 is
  not in our resources, so: strip-font digits, black, with a one-pixel white outline
  (render.s FLOATMAKE -> FLTBUF, cache image 3), for 60 updates, redrawn each frame
  as a sprite (the Mac draws it once, so the glider could wipe parts of it).

## Memory (2026-11-22, user: "do 1 and 2")
1. Hot variables in zero page (core + BBC renderer; BBC &00-&8F, C64 $02-$8F, both
   cleared by START): BBC main -687 bytes, bank 5 -191, C64 -530.
2. BBC start-up code in BOOTI (*LOAD at &5610 by !BOOT, above BURN &3000-&5607): the
   first room file loads over it.  The loops that write shadow RAM (CLRSHADOW,
   SHADOWCOPY) stay below &3000: with ACCCON X set, instruction fetches from
   &3000-&7FFF come from shadow RAM too.  START ends jmp BEGIN (jsr NEWGAME in main
   code: the room build overwrites BOOTI).
Then for the enemies (BBC):
- bank 5 / cache boundary moved &BA00 -> &BB00 (B5 = font + FARCODE + FARCODE3).
- core FARBSS -> &0900-&0AFF (cassette / RS423 buffers: DFS game, serial unused) -
  NOT VERIFIED on b-em / hardware yet.
- FARCODE2 (band code: pages nothing) and the erase lists (28 per buffer) in main RAM
  after RODATA.  Main RAM free now: ~80 bytes (&2FB0-&2FFF); BSS to &075F.
- C64: enemies stubbed (NO_ANIM): anim.s is 953 bytes and nothing persistent has room
  (from $8800 up is the load buffer during a room build).  Needs a C64 memory plan.

## Milestone 3 (2026-11-22, started; NOT TESTED)
Enemies (core anim.s, BBC drawing): ReadyRoom / ResetAnimate / MoveAnimates, glider hit
(BiteIt), band hit (crushed: falls, +300 / 200 / 100).  Pictures in the room cache at
one shift each: darts start at 512 and move 8; copter start x rounded to a multiple
of 8 (+4 for an odd phase) so phase and shift step together; balloon x to a multiple of
8 (start positions are random anyway).  Biggest room set in The House now 2,522 bytes.
Measured over all houses (worst room, hazards + enemies): 3.5 KB with these rules -
cache is bank 4 2,622 + bank 5 1,064 bytes, so some other houses may not fit (the tool
asserts per house).
Mac bug not reproduced: a band could "hit" a dart that had not appeared yet (its rect
sits off the right edge until it comes in) and score 300.
House chain (user 2026-11-22: "should carry both, this is meant to be a full port"):
make_data follows nextFile (The House -> The House 2) and writes per house file k a
header Hk (rooms, next?, ROOMBG / ROOMCOND / ROOMTILES packed 3 bytes a room - loaded
at HDR by HAL_LOADHOUSE: no per-house tables in the program now) and groups Gknn.
Core: AdvanceAFile (ADVFILE: roomScore into suppScore, visits cleared, next header,
house state fresh); Advance past the last room / stairs (room - 40) / Transport
(room - numberORooms) as the Mac; leaving room 1 or the last file ends the game as
"Completed" (ROOM = 0).  Fixed: a stairs target still outside the new file ends the
game (the Mac went on with a bad roomAt).
BBC disc: bbc_assets.layout() puts each house file's groups and each background on a
side (GDRV / BGDRV tables in the program, names ":d.G1nn", "SRLOAD :d.BGn"); now
side 0 30 files 180 KB, side 2 22 files 193 KB (of ~199 KB each - full).
Game over (user: "do the same as the Mac" - scores saved to disc): BBC overlay GOVER
(gover.s, loaded at &3000 by HAL_GAMEOVER): GameOver screen (score 4x in the strip
font, DissBlocks from a picture built in bank 4, the GameOver letters from the sheet,
falling and shaking), SortHiScores into SCORES (from the first house file's own
table, 20 x 56 bytes), name entry (playerName kept for the session), OSFILE save
(a disc error - write protected - is caught, BRKV), the table on one 320 x 256 page.
Not yet: ClosingAnimation + the idle picture (house completed), sounds, title / menus;
C64 game over (HAL_GAMEOVER is rts there).
Open: tests for all of milestone 2 and 3 (sim model must draw cycle objects, burning,
shredding, bands, enemies, floating score; the C64 model must not).  C64: hazards,
burning, bands, enemies as sprites; item removal.

## Compression (2026-11-22; user: "download into ~/retro/tools and build as needed")
LZSA2 (Emmanuel Marty's lzsa, cloned + built with `make CC=gcc` in ~/retro/tools/lzsa;
tools.cfg LZSA=).  Measured with zlib first (decoders like ZX0 / LZSA2 land close):
backgrounds 120 KB -> 33 KB, group files (both houses) 216 -> 90 KB.
- tools/lzsa2.py: packs (`lzsa -r -f2`), and holds a Python model of our decoder, which
  re-expands every file and proves in-place unpacking safe; a packed file = block + its
  length (2 bytes).  source/core/lzsa2.s: our 6502 decoder (299 bytes, written from the
  format description, not lzsa's asm), core scratch only.  `make lzsa2-test` runs it in
  sim6502 on every disc file: all 49 ok, 0.2-0.5 s CPU each (slowest 0.65 s).
- BBC: files are loaded at their own address, ending at &5800, and unpacked in place to
  &3000 (groups) or into bank 7 (backgrounds: the file goes where the group was, so the
  group cache is invalidated by a background load).  The decoder is file DEC7 in bank 7 at
  &BED0 (*SRLOAD in !BOOT); backgrounds are limited to &3ED0 bytes unpacked (largest
  16,033).  Disc now: side 0 100 KB, side 2 65 KB (was 180 / 193 KB of ~199).  Main RAM
  grew by the glue but the old *SRLOAD code went; erase lists cut to 20 entries (the
  most any shipped room draws is 18): 38 bytes free.
- C64: same files (header = $C800 - length), unpacked in place to $8800; decoder in the
  HIRAM copy at $CD41.  All 40 rooms of The House now fit one 1541 side (369 blocks) and
  load in less than half the time.
- NOT run: the game sims (BBC / C64) since this change, only the decoder test.
Possible later: backgrounds as 8 LZSA2-packed panels decoded straight into the clean room
columns (a panel = 8 columns x 344 = 2,752 contiguous bytes): no PackBits step, no
BGROWS, no 8-byte copies, and bank 7 would hold ~3 KB packed instead of 16 KB unpacked
(~12 KB free).  That frees bank 7 only, not main RAM / bank 5, so it only pays if far
code moves to bank 7 (the FARCALL trampoline would need a bank per target).

## Bugs found by the user's first run of the milestone 2/3 build (2026-11-22)
- BBC "Bad program" in room 3 (the BASIC error screen after a BRK): collecting room 3's clock.
  NEARCALL (far code -> main-RAM routine that pages room banks) put its "page bank 5 back"
  code after the jsr, in bank 5's address range: with a room bank still paged the CPU ran
  clean-room pixels.  Rooms 1 and 2's clocks are in room columns 40+ = bank 5, where the far
  code happens to live, so those worked by luck.  Fix: the callees (REMOVEITEM, HLINE2,
  BUILDROOM) end with FARRESTORE (page bank 5) and NEARCALL is a plain jsr.  The sim never
  showed it: pickup_test only used room 1.  Now pickup_test runs room 1 AND 3 (bank 4), and
  I found it with the sim started on random garbage in all unloaded RAM (see below).
- C64 "can't collect clocks": NO_ITEM_REMOVE (the group file is gone after the build).  Now
  KEEPITEMS copies the room's item block less the 'with' bytes to ITEMBUF ($DB00, RAM under
  I/O, 1,280 bytes; worst room of The House / House 2: 892; c64_assets.py checks) and
  REMOVEITEM reads it with $01 = $34 + interrupts off.  C64 pickup_test added (rooms 1, 3).
- C64 (found by the sim, would have shown in VICE): the START copy of FARCODE2/3 + DEC to
  $CD40 rounded up to whole pages and ran past $CFFF into the VIC registers, zeroing the
  sprite colours (glider white layer drew black).  Now copies exactly the byte count.
Debug technique worth keeping: start the sim with random bytes in everything the program
does not load (&0900-&0AFF, main RAM above the code, banks 4-7 outside the loaded data)
and play: finds uninitialised-variable and wrong-bank bugs that a zeroed sim hides.  Do
not randomise the loaded data's zero bytes (my first try corrupted the program itself).
Sim results now: BBC sim_test 1-3 60: room build, cycle objects, both pickups, play PASS.
C64 sim_test 1-3 400: room build, both pickups, 127-frame pixel check PASS.

## Title program (BBC, 2026-11-22; user: "let's do the title stuff, focus on BBC; its own
## program that chains the main")
Boot: !BOOT loads the banks (SPR6, B5, DEC7) and *RUNs TITLE.  TITLE (source/platform/bbc/title/
title.s, runs alone at &0E00) shows the menu and chains `LOAD BOOTI 5610` + `RUN GAME` (the
main program, formerly GLIDER).  When a game ends the game-over overlay (after switching off
the vsync event - its handler is in the game's code - and restoring EVNTV) runs `RUN :0.TITLE`.
- Menu = the Mac's idle picture (PICT 200, cropped 320x256 at (192, 86)) with the title and a
  menu panel (Start game / High scores / How to play), a glider and a paper plane flying across
  (the Mac's DoIdle: 4 px a frame; pre-shifted by 0 and 4), Up / Down / RETURN or SPACE.
  Static screens are drawn in Python (tools/title_assets.py, with the game's font and the
  Mac art): TMENU, THELP1, THELP2 (LZSA2-packed, unpacked by the game's DEC7 decoder: the
  menu into bank 7 = the clean copy the sprites are erased from, the help pages straight to
  the screen).  High scores = scores.s DRAWHI (shared with the overlay).  Previews:
  build/bbc/preview_*.png.
- gover.s was split: gfx.s (text / pixel drawing, now any integer scale), scores.s (SCORES
  load / save / table), gfx.inc; the title includes the same files.
- The title keeps the game's zero page addresses for the decoder (title_zp.py reads them
  from glider.dbg): DEC7 is shared and hard-codes them.
- Disc: side 0 27 files, side 2 31 (DFS maximum; space is fine, 89 / 87 KB).  The layout
  tool now places each house chain on either side.  More houses will need more discs (or
  fewer, larger groups).
- Tests: `make bbc-title-test` (menu / help / flyers pixel-exact, keys, the chain),
  `make bbc-gover-test` (overlay: name entry, SCORES saved at the right rank, event shutdown,
  chain).  Found by them: the title's sprite move compared x unsigned (never moved).
- Not done: credits / about page (wrong: the About box is all resources - Glider_405/Glider.r, a DeRez
  listing of the application's fork; done 2026-12-01, see "About page" below), house selection (one chain on the disc), sound
  option, key remapping, joystick, cycling tips / high scores as the Mac's idle mode does.

## Closing animation, pause, mirrors, windows, sound (BBC, 2026-11-22; user: "do that")
- Closing animation (G-PlaySetUp.p ClosingAnimation), in the game-over overlay (gover.s CLOSING,
  runs first when ROOM = 0: the house completed or left by the front door): the farm picture
  (TCLOSE: PICT 130 cropped to 320 x 256, the 512 px caption redrawn in our font) dissolves in,
  200 frames of the twister (1 px left every 4th frame, pictures 1 2 3 1 ...), the tiny glider
  (2 left, 1 up every other frame) and a 1-in-20 lightning bolt; RETURN / SPACE ends it.  The
  twister cannot be pre-shifted (1 px steps): TCSPR holds mask + data rows and BLIT shifts at run
  time (transparent bytes skipped); erase = RESTRECT from the clean picture in bank 7 (DISSBLOCKS
  now takes its source bank from CLEANBANK).  A frame is 3 vsyncs from its start (the Mac: 4 of 60
  ticks) or as long as the drawing takes.  gover_test.py: 12 frames pixel-exact vs a model, all
  200 run, files + chain.  Sound 17 (thunder) not yet.
- Pause: P toggles (KEYS), STEP skips LOGIC / CAMERA while PAUSED, the strip says "Paused: P go,
  Q quit"; Q while paused ends the game (GAMEEND -> overlay -> title).  The T / R developer
  keys and the raster timing bar are now `DEBUG` builds only (-D DEBUG).  sim pause_test.
- Windows: an open window (the window object's isOn; only The House 2 room 22 in our two houses)
  makes MoveGlider add Randomize(11) - 5 to liftAmount and shiftAmount (core WINDRIFT, far code;
  C64 gets it too).  Closed windows: only the lightning flash is missing (cosmetic, needs sound).
- Mirrors (3 rooms of The House): MIRROR flag + rectangle (the object inset 5) in the cycle block
  header (now 12 bytes: count, platform offset, flags, l t r b); BBC MIRRORDRAW draws the glider's
  picture 16 left / 32 up, clipped to the rectangle (DRAWSPR gained a byte-column clip: whole
  columns inside only).  sim mirror_test pixel-exact at 4 positions.
- Bugs found on the way: STATEINIT cleared its variable block with dex / bpl, which only works up
  to 128 bytes - the block grew past that and a new game kept the old score / state (now a safe
  loop + an assert).  Moved to make room: HAL_REFRESH -> bank 5 (BBC), KEEPITEMS -> the C64's
  high RAM copy, the bank 5 / cache boundary &BB00 -> &BC00.
- Sound: BBC done 2026-11-29 (see "BBC sound" at the end); tools/sound_extract.py reads the PCM out of snd.r (DoTheSound(n) =
  resource 1000 + n, 22,257 Hz, 30 sounds, 0.03-2.8 s); tools/sound_synth.py converts each to SN76489 frames (20 ms: one tone
  channel + noise, 2 dB steps) and writes WAVs of original and conversion to build/sound_preview/ (`make sound-preview`).
  C64 (SID): not started.

## Soak test and C64 pause (2026-11-22)
- `make bbc-soak [SEED=n]` (source/platform/bbc/soak_test.py): all 63 rooms of both houses, 120
  updates each, random keys every 6 updates, random glider position every 40, lives / bands /
  energy topped up, power-on garbage in every byte the program does not load.  Reports BRK /
  illegal opcode / runaway with the 14 instructions before it.  Seed 7: PASS (about 20 minutes).
  Run other seeds after any change to far / near calls, bank paging or the cache.
- C64: pause (P, Q while paused) like the BBC, replacing the developer T / R keys; sim pause_test.
  C64 main program has 36 bytes free; hazards, enemies, burning / shredding / bands / floating
  score, game over and the closing animation are still missing there and need a memory plan
  first (persistent free RAM is only $CF65-$CFFF; $8800-$C7FF is the load buffer during a build).

## C64 memory plan (2026-11-22; a plan, no code yet)
Missing on the C64: hazards (candle, outlet, grease, drip, toast, ball, fish, tea), enemies,
burning / shredding glider, bands, floating score, mirrors, game over + high scores, closing
animation, title.  Facts measured today:
- Resident program $0801-$30FF is full (36 bytes free).  The only other persistent free RAM:
  $CF65-$CFFF (155), $BF40-$BFFF (192), $FF40-$FFF9 (186), $0334-$03FF (204), $DB00-$DFFF
  (1,280: ITEMBUF).  $8800-$C7FF is the load buffer: every room build overwrites it.
- Porting the BBC drawing (ERASE / RESTORE / DRAWSPR / SPRCOL / VCLIP / DRAWALL, burn, band,
  float, mirror) = about 1.7 KB of BBC code (the C64 has no banks: maybe 1.2 KB); enemy logic
  (anim.s) 0.95 KB; band / float sprite handling ~0.35 KB.  So 1.2 KB for hazards, + 1 KB
  enemies, + 0.35 KB band / score.  Build-only code (OVERLAY, BACKGROUND, ITEMS, BUILDROOM...)
  is ~1.2 KB; START is 231 bytes (run once).
- Pictures: the BBC's per-room pre-shifted sets (worst room 2,522 bytes with enemies) work
  here too - hazards never move sideways - but there is no cache RAM.
Plan:
1. Data stays where the disc put it.  The C64 group file puts the play-time data (item
   'without' bytes <= 892, hazard + enemy pictures <= 2,522 pre-shifted, cycle block) at file
   offsets $0580-$17FF = $8D80-$9FFF in the load buffer, the one stretch that is neither
   screen A / sprite slots (below) nor bitmap A (above) and is not touched after the build.
   That drops ITEMBUF + KEEPITEMS (1,280 bytes under I/O, ~114 code).
2. Software sprites into the hidden bitmap, as on the BBC: per-buffer erase lists, erase from
   the clean room ($3102), draw keep / data columns (hazards do not move sideways, so their
   shift is fixed per room: pre-shifted by the asset tool).  Cost ~6-13 k cycles per object
   per frame: 1-3 objects fine, a crowded room slows to ~12-15 updates/s (the BBC holds 25).
3. Band = hardware sprite 6, floating score = sprite 7 (24 px: up to 4 digits).  Burning /
   shredding glider: software blit with run-time shift (a 3 s effect: slow frames are OK).
4. Code space: the renderer (~1.2 KB) goes under the I/O area ($DB00-$DFFF after item 1) and
   runs with $01 = $34; that needs the IRQ to work in both memory configurations (RAM IRQ
   vector at $FFFE -> a handler that saves $01, switches it, runs IRQBODY, restores it).
   Enemies (+1 KB) need ~1 KB more: START -> INIT area (-231), drop the prototype build timer
   (-150), and a decision on the rest (compress the glider sprite data, or load the
   build-only code with each room).  Not all of this fits: hazards + band + score do, enemies
   are the open item.
5. Game over / scores / closing / title as overlay and chained programs (KERNAL LOAD / SAVE
   of SCORES; VICE may have the disc write-protected).
Decision needed from the user: scope (hazards first, enemies later?), and the acceptable
update rate on a crowded room.

## C64 hazards (2026-11-22; user: "let's do what we can for now, the frame rate will be ok")
Done and tested (`make c64-test` objects_test: 10 rooms, every kind of cycle object, pixel-exact against
tools/objects_model.py with the object in view; 25 updates/s in all of them, ball rooms ~21):
- One room file per room on the C64 (ROOMSPERFILE = 1; tools/c64_assets.py room_file): the record, then
  the play-time data (items, cycle block, picture tables + pre-shifted pictures: worst 2,659 bytes) at file
  offset $0580-$17FF = $8D80-$9FFF, which nothing touches after a build; overlays from $1800 (build only).
  ITEMBUF / KEEPITEMS gone (REMOVEITEM reads the loaded file as on the BBC).
- Software objects (source/platform/c64/objects.s, 1,059 bytes in RAM under the I/O area at $DB00, run with
  $01 = $34 through the resident OBJCALL): restore + redraw in the shown bitmap each update, per-bitmap erase
  lists, composited from the clean room, the toast clipped; a redrawn bitmap gets its objects just before the
  flip.  The raster IRQ works with all RAM (RAM vector $FFFE -> IRQRAM in high RAM).
- LOOP: a slice of the redraw after every update (a heavy update used to starve the redraw).  The prototype
  timing border is gone.  Main program: 36 bytes free.
Next: band (sprite 6) + floating score (sprite 7), burning / shredding glider, game over / scores / closing /
title as overlays; enemies still need ~1 KB we do not have.

## C64 band + floating score (2026-11-22)
Band = hardware sprite 6 (3 phases, black pixels of bandRct; `build/c64/band_data.inc` from
tools/c64_assets.py), floating score = sprite 7 (up to 4 digits of the strip font, black: a sprite has one
colour, so no white outline as on the Mac / BBC).  Slots: $8740 / $8780 (bank 2, pointers $1D/$1E) and
$C580 / $C5C0 (bank 3, $16/$17).  SPRPOS ends with OBJCALL 3 (OB_SPR in objects.s), so the sprites follow
every flip with the glider.  IRQ copies 8 sprites.  Main program cost: ~10 bytes.
The object code no longer fits under the I/O area: IOCODE ($DB00, 1,272 of 1,280 bytes), IOCODE2 ($0334, the
cassette buffer, the score builder), IOCODE3 ($FF40, RAM under the KERNAL, OB_PLACE); START copies them.
Test: sim_test.py `sprite_test` (registers, slot data in both banks, three band / score cases).

## C64 memory freed (2026-11-23)
- START moved to the INIT area (segment INITCODE; `$080D: jmp STARTI`; INIT is now $1600 long): +261 bytes of main program.
- The glider / shadow sprite data (2,816 bytes under the I/O area) is now one LZSA2 block per 256-byte image
  (1,950 bytes + offset table, padded to $0800); SPRITES unpacks the image it needs to SPRTMP ($DF00) with the
  resident decoder, then fades / copies to the slots (UNSPR in main.s).  IORAM now $D800-$DEFF.
- Now free: main program $301A-$30FF = 230 bytes; under the I/O area $DCF8-$DEFF = ~520 bytes, and IOCODE2
  ($0334) / IOCODE3 ($FF40) could fold back into it (+271) -> ~790 bytes for enemies under I/O.
- Not done (bigger): build-only code (~1.2 KB of the 4 KB FARCODE) could be loaded with each room; the strip
  font (900 bytes) could be trimmed to the characters used.

## C64 enemies (2026-11-23)
Darts, copters, balloons work on the C64.  The logic (core anim.s, 965 bytes) is NOT resident: it is linked at
ANWIN = $9800 (link.cfg ANWINMEM -> build/c64/ANWIN.bin, starts with a jump table) and tools/c64_assets.py
`add_code` puts it into the room file of every room with enemies (file offset $1000, inside the play-time
window; the room's data must end below it - asserted; make_disc.py and sim_test.py both call add_code before
packing).  Main program: four stubs (ANINIT / MOVEAN / ANHIT / BANDHIT: skip when the room has no enemies,
else `jmp ANWIN+n`).  Drawing: objects.s OB_ENEMIES after the cycle objects (pictures: CBASE[14] + DA_FRAME,
at their fixed shift).  Rooms with enemies: 20 of 80 (+1 KB each on disc, ~24 blocks on the d64).
Tests: sim_test objects_test over ENEMY_ROOMS (pixel-exact, all three kinds, moving) and enemy_test (they
appear and move, a band on one scores).  The model uses the fixed copter masks (rr.sprite_masks).
Free now: main program $3042-$30FF (190 bytes), under the I/O area ~680 bytes.  The same trick (code in the
room file) can carry other rarely used code: burning / shredding, mirrors.

## C64: room-build code in the room files; burning and shredded glider (2026-11-23)
- OVERLAY / ITEMS / CYINIT (+ CYSETUP) only run during a room build.  They are core code in BUILDCODE ..
  ENDBUILDCODE (core.inc macros); on the C64 (BUILD_WIN) they are linked at BUILDWIN = $B800
  (build/c64/BUILDWIN.bin, a jump table first) and c64_assets.add_code puts them into EVERY room file at file
  offset $3000 (898 bytes, loaded with the room, gone after the build).  Main program +375 bytes free.
  The room files are padded to that offset (d64: 563 of 664 blocks for 40 rooms).
- Burning glider (M_BURN): glideRct 24-27 (48 x 36) as sprites 0-7 (black / white layers; 4-7 are the shadow's
  and the band's / score's, so those are hidden meanwhile; 6, 7 white via SPC6 / SPC7 which the IRQ copies).
  Stored: right-facing pictures only (BURNSPR, 683 bytes LZSA2 under the I/O area); the left-facing ones are
  mirrored when unpacked (glideRct 27 vs mirrored 25: 2 mask pixels of 1,776 differ).  Code: platform/c64/burn.s.
- Shredded glider (M_SHRED): a software object (burn.s OB_SHRED) from the room's SHREDI picture, clipped at the
  glider's top; the glider's sprites are hidden.
- Tests: sim_test burn_test (slots of both banks, positions, colours), shred_test (room 21, pixel-exact).
- Free: main program ~485 bytes, under the I/O area ~40.

## C64 mirror (2026-11-26)
The glider's reflection in rooms 4, 17, 30 of The House (G-PlayActive.p DrawScene: glideRct[srcNum] CopyMask'ed 16 px
left / 32 px up, SetClip(mirrorRgn); none while burning).  The glider is hardware sprites and all 8 are in use, so
it is drawn in software into the bitmap (platform/c64/mirror.s):
- Clipped to the mirror pixel by pixel, as on the Mac (the BBC clips to whole byte columns: could follow).
- Picture: the glider image the sprites came from (SPRTMP, $C600; SPRKEY says which image is there, $FF after a
  room build or the burn code wrote over it); re-unpacked when srcNum differs (a turn shows the turning picture,
  the mirror keeps glideRct[srcNum]).  Pre-shifted on demand into a cache of all 8 pixel shifts for the current
  srcNum, so a straight flight builds nothing.
- Drawing: its own record per bitmap (column, lines); the new reflection is drawn over every byte of its 7 columns
  ((clean AND keep) OR data), so only the part of the old one outside the new one is restored (nothing when the
  glider has not moved).  Line ranges cut to the window once per pass.  Not through OB_ONE / the erase lists.
- Memory (only in rooms with a mirror, none of which has enemies - c64_assets asserts both): the room file's
  play-time window holds the cache at $9160-$9A1F (the room's data must end below: room 30's ends at $9151),
  MIRCOLM (80 clip masks from the asset tool) at $9A20, the code at $9A70-$9FD7 (40 bytes free); scratch
  variables in the RAM under the KERNAL after IOCODE3, $FF8D-$FFEF (8 bytes left before $FFF8).
  Resident cost: OB_DRAW calls MIRWIN first when MIRROR (before the picture-table check: room 4 has none),
  OB_INIT and the burn unpack set SPRKEY = $FF, SPRITES records it.  Under the I/O area: 25 bytes free.
- Cost (sim, NTSC cycles per update): 8,700 still, 8,800-12,200 flying through it (was 24,000-37,000 with the
  first version through OB_ONE); rooms 4 and 30 keep 2.0 frames per update with the reflection on show.
- Tests: sim_test mirror_test (room 4: 11 positions incl. all four clipped sides, pixel shifts, a turn,
  srcNum 1-3, glider gone; pixel-exact; counts the reflection pixels on show so it cannot pass empty);
  `ONLY=mirror make c64-test` runs just that.  The check pauses the game (nothing moves, updates still draw) and
  compares between updates with no flip / redraw pending - the C64 redraws objects in the shown bitmap, so a
  snapshot half way through an update shows a half-drawn picture (on real hardware too: the known flicker).
  The C64 model draws the reflection, so objects_test room 30 covers it as well.

## C64 title, closing animation, game over + high scores (2026-11-26; user: "save to disk, at least get the code in")
One overlay file OVL (source/platform/c64/ovl.s), loaded at $3200 (the clean room's area: free whenever no room
is played) by HAL_TITLE (GAME, before every game) and HAL_GAMEOVER (core GAMEEND), linked with the game (so it
calls KDO, LZSA2, RANDOMIZE, FONTD ...) and wrapped in `.scope OVL` so its names cannot clash.  Jump table:
+0 title (returns when "Start game" is chosen), +3 game over (closing if ROOM = 0, GameOver, SortHiScores,
GetName, SCORES saved, DrawHiScores), then the title.
- The BBC's code is shared, not copied: gfx.s, scores.s, gover.s and the title's menu loop / highlight bar /
  flying sprites (now title_loop.s, title_bar.s, title_spr.s in platform/bbc) take their platform values from
  gfx.inc (PLATFORM_C64: screen $A000, 200 lines, 32 pages, the hidden picture at $6200 = screen + VOFF pages,
  no bank paging, 9-line high-score rows, 16-px DissBlocks in 12 rows, Mac ticks = FRAMES at 60 Hz) and a few
  `.ifdef PLATFORM_C64` blocks (keys, name input, file loads, line clipping).  The BBC binaries GLIDER, GOVER,
  TITLE, B5, BOOTI were checked byte-identical after the refactor (before the camera change).
- Screen: bitmap A (bank 2, screen RAM $8800 = $01), sprites off, the raster IRQ on for FRAMES.  Packed files
  load at their own address ending at $C800 (all < 2,240 bytes: below bitmap A's last line - make_disc asserts)
  and unpack to $6200; raw TSPR / TCSPR to $5600; the overlay ends at $51AD.  The next room build puts back the
  screens and sprite slots (HAL_LOADING / HAL_ROOMREADY), so the overlay may use all of $3200-$C7FF.
- Assets: tools/c64_ovl_assets.py (320 x 200 versions of title_assets.py's screens: menu crop at y 121 with a
  black band for the key hints, help in four pages, the farm picture at y 70 with the caption at 142; LETTERS,
  ROWLO / ROWHI, title_data.inc / close_data.inc) -> build/c64/ovl/, previews build/c64/preview_*.png.
- Keys: menu CRSR DOWN (SHIFT: up) or joystick 2 up / down, RETURN / SPACE / fire; RUN/STOP = the BBC's ESCAPE;
  the name through the KERNAL (SCNKEY once a frame + GETIN; PETSCII letters -> lower case, SHIFT -> capitals,
  DEL rubs out).  playerName at $02A7 (KERNAL-free RAM), cleared by START.
- SCORES: KERNAL LOAD (no file: an empty table); save = OPEN 15,"S0:SCORES" (scratch: the 1541's @-replace is
  unreliable) then KERNAL SAVE.  Errors (write protect) are not reported.  NOT tried on a real drive / VICE.
- Discs: OVL, TMENU, THELP1-4, TCLOSE, TSPR, TCSPR, SCORES on both; the .d64 still holds all 40 rooms (653 of 664
  blocks).
- Test: `make c64-ovl-test` (source/platform/c64/ovl_test.py): menu + flyers pixel-exact, keys / joystick, the four
  help pages, RUN/STOP, the table (Python model of DrawHiScores), a game over with a typed name: SCORES scratched
  and saved with the entry at the right rank, table with the row inverted, back to the title and a new game;
  closing: 12 frames pixel-exact, files.  PASS.  sim_test.py boots through the title now (Machine.boot), and its
  labels() names the overlay's symbols OVL::NAME.
- Not done (both ports): sound; the GameOver letters screen is not pixel-checked (as on the BBC).

## Title flyers flicker (2026-11-26; user: "on the title screen in both versions, the gliders are quite flickery")
Cause: title_spr.s erased both flyers, then drew both, on the visible screen, ~63,000 cycles (BBC) / ~66,000 (C64:
four frames) - the beam saw them erased or half drawn.  Now (shared title_spr.s / title_loop.s):
- each flyer drawn in one pass, every byte written once as (clean AND keep) OR data; only the columns it has
  left are put back first; row pointers stepped, not recomputed (multiply loops per row).  Close together
  (|dx| < 72, rare) the old exact way.  ~8,000 cycles per flyer on the C64.
- the glider after the first VSYNC of a loop pass, the plane after the second;
- timed against the beam: C64 VSYNC = raster line 130 (just below the flyers; D012 read before D011's bit 8 -
  the other order mis-read line 255 -> 256 as line 0); BBC VSYNC = OSBYTE 19 + 8.3 ms (Mode 4 vsync at line 272,
  the flyers end at line 81).  Checked in the sims: no write to the flyers' rows while the beam is on them
  (C64 300 halves; BBC all writes 15,600-36,000 cycles after the vsync).  The sim C64 now has a raster line
  (Machine.raster(): D011 / D012 reads).
Not done: in-game sprite flicker (user: matters less there).

## C64 vertical camera: the BBC's rule, faster redraw (2026-11-26; user: "the camera in the BBC is good ...
## simply aim for a faster redraw")
- Real hardware (user): the jump camera made it unplayable.  Now the C64 uses the BBC's rule and pan again
  (default), with V cycling CAMVMODE: 0 pan (BBC speed), 1 half-speed pan, 2 jump - to compare on the machine.
- Redraw: SLICE's column copy is now COPYCOL (lda src,y / sta dst,x, 24 cells unrolled, 8 passes; DPATCH at
  columns 0 / 32, SPATCH per column): 133,000 -> 124,000 cycles a view.  Measured per column: copy 1,837, source
  patching 1,032 - the patching needs ~360 bytes unrolled to get cheap; main RAM has ~20 left.  The real limit:
  ~7,700 bytes at >= 9 cycles each per view, and the clean room's column layout (344 bytes per column, written
  that way by the shared room build) stops a plain row copy.  A row-major C64 clean room (~80,000 a view) would
  mean rewriting the C64 room build, objects, mirror, item removal.
- So a pan still shows as jumps of ~5 cells; VIEWMGR now aims each redraw at where the pan will be when it is
  shown (CAMY moved towards CAMTY by LEADV: 5 / 2 / 0 cells), so the jumps come on time, not ~4 updates late:
  sim, a fall from the ceiling: view 0 -> 6 -> 7 -> 11, then 11 -> 17 -> 18; the glider stays at screen lines
  57-123 throughout.
- Tests: camera_test (C64 now the pan, as the BBC), c64-test, c64-ovl-test PASS.

## C64: glider vanished after every pickup (2026-11-27; user: "in the C64 version only, collecting items also
## results in you dying")
HAL_REFRESH (core REMOVEITEM after a pickup; grease spills) set VIEWX of both buffers to $FF to force a
redraw - and SPRPOS turns every sprite off while the shown buffer's VIEWX is $FF, so the glider disappeared
until the redraw was shown.  Now the views stay known and a per-buffer STALEB flag says "picture out of
date": VIEWMGR redraws a stale shown view and never flips back to a stale hidden one; a redraw under way
starts again from column 0.  HAL_REFRESH moved to FARCODE2 (main RAM: 17 bytes left).  The sim's pickup
test now checks the glider's sprites stay on for 20 updates and the redrawn view has no item
(`ONLY=pickup make c64-test`); it fails with the old code.  A sweep of every pickup in rooms 1-40 found no
crash caused by the pickup itself (every crash also happened with the item disabled).

## Vent markers (2026-11-27; user: "drawing a shadow to show where the vents are when we are looking at the top of the room")
A lift (event kind 2: floor vents, steam) is an updraft column from y 44 to the floor (325) in nearly every room of
The House (a few start lower), 16 px wide; a blower (kind 3) a downdraft from the ceiling (y 24) down to some line.
When the window shows part of such a column but not its source, a row of arrows is drawn at that edge: up arrows on
the window's bottom cell row for a lift (its bottom is below the window, its top not), down arrows on the first room
row below the strip for a blower.  6 lines of the 8 line cell (lift: lines 2-7, blower: 0-5), $00 $18 $3C $66 $C3 $00
(and mirrored): white above and below so it reads on any background.  Nothing is stored per room: core marks.s
(MARKS) scans the room's events (RECORD) in cell units, MK_VX / MK_VY = the window's first column / row, and calls the
platform's HAL_MARKSPAN (row, MK_C .. MK_LAST, MK_K) per run of cells.  tools/marks_model.py is the model both
simulators' pixel tests use (it also says which cells).
- C64 (markhal.s): the code is a window of the room file at $9C00 (330 bytes, platform.inc MARKWIN, link.cfg
  MARKMEM), in every room except the three with a mirror (4, 17, 30: mirror.s fills their window; `OB_MARK` checks
  MIRROR).  objects.s OB_MARK runs after OB_DRAW: into the shown bitmap every update, into a fresh bitmap when its view
  is done - the cells are simply stamped again, nothing is erased (a new view is drawn from the clean room).  Markers
  are over the software objects, under the glider's hardware sprites.  Resident cost: 15 bytes of IOCODE.
- BBC (bbcmark.s, bank 5): MARKENTRY (from the start of DRAWALL, so markers are under objects / shadow / glider) reads
  CAMX / CAMY; each run is an erase list entry with the synthetic image $F0 + width (RESTORE builds its DESC: width
  columns of 6 lines from SY0), so the next update puts the clean room back before the screen ring scrolls.  A full
  erase list (EL_MAX 20) drops the marker, never an object.  The code needed ~345 bytes of bank 5, which was full
  (12 bytes free): the picture cache boundary moved &BC00 -> &BD80 (platform.inc CBASE / SHREDI / CHDR, bbc_assets.py,
  link.cfg B5 size; moved again, to &BE80, by the HLINE2 fix below); both houses' biggest room sets still fit (tool
  asserts).  NOTE for the sound plan: bank 5 has ~190 bytes free, its cache pictures ~170 bytes (bank 4 holds 2,622).
- Tests: `ONLY=marks make c64-test` / `bbc-test`: the camera parked at the top / middle / bottom of rooms with lifts and
  blowers (the BBC also moves it on a few rows so old markers must be erased), pixel-exact; the other pixel tests have
  the markers in their models.  A pitfall found on the way: the BBC test reset MODE just before comparing, which made
  a glider overlapping a blower look wrong - not a marker bug.
- Not done: a height cue when the floor / ceiling is out of view (the shadow is off screen then); mirror rooms on the C64.
- Side effect: every C64 room file carries the 330-byte marker code (about one more disc block each once packed), so
  the .d64 (1541 timing disc) now holds rooms 1-36 (646 of 664 blocks) instead of 1-40; the .d81 has everything.

## BBC: HLINE2 ran from bank 5 (2026-11-27, found by `make bbc-soak`)
The grease spill line (core rooms.s HLINE2) pages the room's clean-room bank to write into it, so it has to run from main
RAM - its comment and HAL_REFRESH's say so - but its `.code` had gone missing and it was linked into FARCODE (bank 5).
With the room bank paged, the next instruction came from bank 4/6/7 data: a spill line in the left half of a room
(x < 320; the cycle test's room 13 happened to have it in bank 5's columns) crashed the BBC.  Reproduced on a build
without any of today's changes (the soak failed there too, from room 28).  Fix: `.code` before HLINE2 (+ XCOL / RMASK /
LMASK, 138 bytes of main RAM), and to pay for it FARCODE2 (249 bytes: HOUSESTATE, FIREBAND, HANDLEBAND - all already
called through FARCALL) links into bank 5 after FARCODE3; cache boundary &BD80 -> &BE80.  Main RAM free: 58 bytes.
Soak test PASS (63 rooms), bbc-test PASS.

## C64 clean room in cell rows (2026-11-27; user: "do the column major C64 work" - taken as the row-major layout below)
The C64's clean room is no longer 64 columns of 344 bytes but the bitmap's own layout: cell (row r, column c) = its 8
lines at ROOMBASE ($3100) + r * 512 + c * 8, 43 rows of 64 cells (platform.inc CLEAN_ROWS).  A window row of the view
is then 320 contiguous bytes in the clean room AND the bitmap: SLICE copies one window row (24 slices, was 40 column
slices) with COPYROW (8 unrolled lda / sta abs,x, operands patched per row: low bytes + 0..7, high bytes; 256 + 64
bytes).  No per-column source / destination patching any more.
- Measured (sim, cycles per full view): 124,000 -> 93,000-97,000 (-24%); a slice is ~3,900 (was ~2,900), so the
  main loop's slice granularity is about the same.  The 8-way unrolled copy is 11 cycles a byte; the rest is the
  operand patches (~500 a row) and abs,x page crossings.  View lag in the flight test: 46 updates at 0 (was 17).
- The BBC keeps its columns: core rooms.s / pickups.s have `.ifdef CLEAN_ROWS` variants of every routine that
  addressed the room by column (BACKGROUND's cell write, FILLBLACK, OVERLAY_R, ITEMS_R, HLINE2, REMOVEITEM).  clean.s:
  CELLP (X = column, A:Y = line -> DP = the cell, A = line in it; keeps X, Y), PUTCOL (SH bytes at SRC -> a column from
  line Y16, crossing cells), GETCLEAN.  OVERLAY_R's column delta decoding (each byte XOR the one two lines up) is
  unchanged: a run is decoded in RUNBUF ($C800, BGROWS: free then) behind the 2 final bytes above it (OVL_START reads
  them from the room, 0 above line 0), then PUTCOL writes it.  No zero guard needed any more.
- Readers: objects.s OB_COL and mirror.s MCOL1 read the clean room per cell with Y (the line in the cell, as the
  destination), the patched source operand + 512 for each next cell (keep / data stay on X).
- Costs / gains: room build +0.25 s of 6502 time (2.30 -> 2.55 s in the sim; OVERLAY writes through PUTCOL).  Main RAM
  free 17 -> 149 bytes (the column copy, its patchers and the guard went); IOCODE 1 byte short at first, the dead `inx`
  in the restore loops paid for it (0 free there now); MIRWIN 23 bytes free.
- Tests: room build of all 40 rooms pixel-exact (sim room_copy reads the cell rows), new `hline_test` (HLINE2 spans in
  one cell, across a cell row's end, clipped, in the last cells: `ONLY=hline`), pickups (REMOVEITEM / PUTCOL), mirror,
  markers, objects, flight pixel check, overlay test; BBC suite unchanged and passing.
- Found on the way: OVL_START set DP before calling CELLP, which uses DP as scratch / output (decoded runs landed in the
  clean room and the build crashed in the boot) - it sets DP last now.

### C64 mirror rooms have no vent markers: why, and what was tried (2026-11-28)
- The marker code is 340 bytes.  A mirror room's window ($8D80-$9FFF) holds data + MIRCACHE (2240) + MIRCOLM (80) + mirror.s (1401):
  room 30 has 20 + 23 bytes free, rooms 4 / 17 have more data room but the code's address must be the same in every room.
- Resident at $C6A2-$C7FF does NOT work: packed room / BG files are loaded so that they END at $C800 (PACKEND), every build overwrites it.
  Nothing else persistent is free (main RAM 149, HIRAM $CF95-$CFFF 107, cassette buffer 10).
- Room build CPU time (sim, NTSC): ~2.9-3.2 s, ~50% LZSA2 (BG + group file), BG_SC 0.36 s, CELLP/PUTCOL ~0.4 s; real-hardware disk time comes on top.

### Taking an item no longer redraws the view; room-change fade; strip shows "Room n" on the C64 (2026-11-28)
- C64 HAL_REFRESH (main.s) now copies the changed cells (CC_COL/SW, Y16/SH) from the clean room into both bitmaps at once, where
  their view shows them, instead of marking both pictures stale (2 x ~95,000 cycles of redraw: "collecting the clocks takes some
  time" on hardware).  STALEB is gone.  Test: pickup_test checks the shown picture right after the pickup.
- Room change fade (user: "do the fade on both versions"):
  - C64: HAL_LOADING fades the screen colours (FADEC: ink black -> dark grey -> grey -> light grey -> white on white paper, 3 frames a
    step, FILLSCR rewrites both screens' colour bytes), sprites stay until the display goes off.  HAL_ROOMREADY leaves the screens
    white; LOOP calls FADEIN when the first view is shown (sprites off meanwhile).  ROOMON: a room is on the screen (OVLCALL clears it:
    no fade-out of an overlay screen).  Test: fade_test.
  - BBC: MODE 4 has no greys, so the ink walks up blue / magenta / cyan / white by brightness (palette entries 8-15, bbcmark.s
    FADEOUT in HAL_LOADING, FADEIN in LOOP after the first frame of the new room is shown); 3 vsyncs a step.
  - The sim's call() runs BUILDROOM / NEWGAME with interrupts on (the fades wait for frames); BBC sim lets a vsync pass at FADEWAIT.
- C64 strip: the prototype's build time (STRIP_NOROOM, SHOWTIME, DIV10, the CIA2 stopwatch) was removed to make room; it shows
  "Room n" like the BBC.

## BBC sound (2026-11-29, user: "the sound is good, let's do the BBC version")
- Engine: source/platform/bbc/sound.s.  The core asks with `SOUND n` (platform.inc: `lda #id / sta SNDNEW`, 4 bytes a site; the
  C64's macro is empty), the vsync event (main.s EVT) pages bank 5 and calls SNDTICK, which starts the sound and writes one frame
  to the SN76489 straight from the interrupt (VIA port A data lines, port B latch bit 0 = /WE: $00 then $08).  A request while a
  sound plays: the same sound goes on, the clicks / ticks (Mac 18, 21, 26 = engine ids 1-3) are dropped, anything else cuts the old
  one off.  The noise control is only written when the rate changes (a write resets the chip's shift register = 50 Hz buzz).
  The data direction register of port A is left at $FF (the OS keyboard scan sets its own).  NOT TESTED on hardware / b-em.
- Scripts: tools/sound_pack.py (frames from sound_synth.analyse): tone token (new period 2 bytes / same period 1), noise 1 byte,
  silence run, "same frame again n times", end.  25 sounds (1-26 except 17 Thunder: the windows' lightning is not drawn on the
  BBC; 27 / 28 keystroke / carriage return and 29 / 30 music not in).  Two homes, a sound whole in one: shadow RAM tail
  $5610-$57FF (496 bytes, file SND, loaded at start-up: LOADSND copies it through SNDPUT, a 21-byte routine put at $07E0 - with
  ACCCON X set the CPU fetches $3000-$7FFF from the shadow RAM, so the INIT code at $5610 cannot do the writing itself) and bank 5
  after the engine (SNDDATA, 87 bytes + the 50 byte table SNDTAB).  The engine reads the shadow part with X set (RDB).  Ids come
  from build/bbc/sound_ids.inc (SNDID_n).
- Memory made for it: picture cache tables in bank 5 moved up (CBASE $BF98, SHREDI $BFA8, CHDR $BFB0, CACHE_MAX 48 -> 20: the most a
  room needs is 4 + 16; no pictures in bank 5 any more, the biggest set, 2,522 bytes, fits bank 4's 2,622); the strip font lost the
  five glyphs { | } ~ DEL (no room name uses them; icons are now characters 123-125, FONTW = FONTD + 752, 94 characters) - this is
  the shared FONT, so the C64 and title program changed too.  Free now: main RAM 2 bytes, bank 5 16 bytes (below the tables).
- Hooks (Mac DoTheSound -> core): 1 crash / bite / burn timeout (logic.s CRASH, BURNSHRED), 2 beam in (RESETGLIDER), 3 thermostat
  (E_AIRON), 4 ball (CYMOVE), 5 / 10 / 13 / 9 / 12 clock / paper / bonus / battery / bands (PICKSND table in COLLIDE2), 6 / 19
  enemies hit by a band (ANSND), 7 drip + fish landing, 8 burn, 11 fire band, 14 grease, 16 transport (E_MOVE), 18 click (power
  switch, light), 20 shred, 21 score tick (BUMP; game over letters in gover.s), 22 / 23 toast, 24 zap, 25 teapot, 26 energy push.
  Not hooked: 3 for fans switched (FLIPOBJ also runs at room entry: it would sound then), 15 guitar (E_PLAY is not handled in the
  core), 17 thunder, 27 / 28 name entry.
- Differences from the Mac: the Mac's SMS plays up to four sounds at once, the chip one tone + noise (a later request cuts the
  earlier); shredding starts the sound once per update (the engine ignores it while it plays, so it re-starts when finished); the
  beam-in sound starts when the glider is set up, not one update later.
- Found on the way: tools/sound_synth.py's preview rendered the noise 32x too slow (shift register clock 4 MHz / 32 / 512 instead of
  4 MHz / 512 = 7.8 / 3.9 / 2.0 kHz); the analysis was right, only the preview was wrong - fixed (old previews in
  build/sound_preview_v1, noisy sounds 1, 6, 11, 15, 22, 23 sound brighter now).
- Test: sim_test sound_test: every sound's frames through EVT -> SNDTICK as the chip registers (a model of the SN76489), X / Y /
  bank preserved, the request rules, SND in the shadow tail, the pickup's SNDNEW.

## Chopper bottom left, room-change stutter, mock-up removed (2026-11-29)
- Copter masks (tools/render_room.py sprite_masks): the neighbouring object's 2-pixel sliver is now cleared per line, not per frame, so
  frames 0 and 4 (rotor reaching column 0) lost it in their last four lines too.  c64_data.inc now depends on render_room.py (it was stale).
- Sounds and room loads: a sound playing while the disc loads stutters (staccato).  "Hey!" is now requested after the transport's
  BUILDROOM, and HAL_LOADING (bbcmark.s FADEOUT) sends SOUND 99 = a script that is just the end token, silencing the chip.
- mockup/ and build/mockup are gone (Makefile target too); tools/make_mockup.py is now tools/sprite_image.py (only sprite_image()).

## BBC sound, the rest (2026-11-29, user: "free memory for remaining sounds")
- The engine (SNDRUN, 242 bytes) moved out of bank 5 into the shadow RAM tail, $5608-$57FF (file SND, link.cfg SNDM, filled to 504
  bytes): with ACCCON X set the CPU fetches $3000-$7FFF from the shadow RAM, so the bank 5 wrapper SNDTICK (FARCODE2) sets X, calls
  SNDRUN and clears it again.  Running from the shadow RAM the engine may page any ROM bank: RDB reads the scripts from the shadow
  RAM (< $8000), bank 5 (< $BF50) or the end of bank 6 ($BF50-$BFFF, file SND6, *SRLOADed by !BOOT; 176 bytes that SPR6 does not use)
  and pages bank 6 back to 5 after every byte.  SNDTAB is in the shadow RAM too.  Layout: SNDCODE, SNDTAB, SNDDS in SNDM; SNDDATA is
  the first thing in bank 5 after the font (it must stay below $BF50); tools/sound_pack.py splits the scripts between the three
  (ENGINE constant = its size).  sound_data.inc / sound_ids.inc are Makefile targets now.
- Result: bank 5 free 22 bytes (was 6), shadow RAM and bank 6 full, main RAM 2 bytes (unchanged).  Disc side 0 has 31 files (the DFS maximum).
- New sounds: 15 Guitar Strum (core E_PLAY = 14: COLLIDE3, at most every 120 ticks like the Mac), 3 Blower On for every power switch
  toggle (the Mac: Click for all, Blower On for a fan switched on - FLIPOBJ also runs at room entry, so no kind test), 27 / 28 Keystroke /
  Carriage Return in the name entry (gover.s), 30 Bass Line = the duh-dum (SNDBASS in FARCODE2, called from LOGICEND through SOUNDBASS:
  every (256 - loopsThruRoom) div 8 + 14 updates, 14 at the quickest, as G-PlayActive.p 2701).  E_PLAY code is under HAS_SOUND (BBC only).
- Still not in: 17 Thunder (the closed windows' lightning is not drawn on either port; the closing animation's bolt is silent),
  29 Music (the Mac plays it at every room entry on its own channel; the chip has one tone channel, it would replace every effect for
  2.8 s) - the user decides.
- Test: sound_test also checks SNDBASS's period at loops 0 / 8 / 128 / 250 / 256 / 1000.

## What the BBC lacks vs the original, and what each needs (2026-11-29, user: all but joystick and the height cue)
- Other houses (the Mac opens any house file): of the 22 house files in Houses/ only The House (+2) builds today.  Raw group overlay (2 rooms,
  must fit the $3000-$57FF buffer, which stays resident while the file's rooms are played): too big (11.5-14.7 KB) for Combo 1-4, Glass 1-2,
  Hands-off, House Full of Stuff 1 / Next Door 1-2, Mad 1-2; fits (<= 10,240): House Full of Stuff 2, House of Doom, Rising Sun 1-3, Lumpy's,
  Usher.  Of those, rooms with 17-25 cycle pictures overflow CACHE_MAX 20 (Doom, Rising Sun, Lumpy's, Usher, Stuff 2), and some BBC group
  files exceed LOADBUF_MAX.  Disc: DFS allows 31 files a side (both sides full with The House's chain), Rising Sun 1 is 120 rooms (~3 discs).
  Needs: a bigger cache table, one-room group files or a bigger resident buffer for the big rooms, a disc per house / chain part.
- Title-side (cheap in resident memory): sound on / off, key remapping (KEYS would become table driven: shorter), About (the Mac's text is a
  DITL in the resource fork, not in our files).  Preferences need a place the game reads at start-up (SCORES file or a fixed address).
- In-game (resident memory: bank 5 22 bytes, main RAM 2): closed windows' lightning + Thunder, the band / battery token pop, the room music
  jingle (161 bytes of script), the Mac's scrolling room transitions (we fade), the 30-tick time bonus pause with its box.  Bank 7 holds the
  unpacked background (16 KB); decoding rows from the packed file would free ~12 KB there for code, but FARJSR only reaches bank 5.

## Sound on/off and Controls (BBC, 2026-11-29)
- The title menu has 5 items: Start game, High scores, How to play, Sound (RETURN toggles; "on" / "off" drawn after the label at run
  time, DRAWSTATE), Controls (CONTROLS: the four actions one after the other: press a key, ESC stops; names from KEYNAMES, the BBC's
  internal key numbers, OSBYTE &7A scan).  tools/title_assets.py MENU_BBC / menu_screen(items, pitch 18); the C64 overlay keeps 3 items
  (title_loop.s: MENU_EXTRA).
- Preferences live at $0AF8-$0AFF (platform.inc PREF_KEYS / PREF_SOUND / PREF_MAGIC = $A5): FARBSS ends at $0AF3, nothing clears them;
  the title sets the defaults when the magic is missing, the game's start-up does too.  NOT saved to disc (power-off forgets them).
  The game: KEYS is table driven (4 keys from PREF_KEYS; freed 21 bytes of main RAM: 23 free); SNDTICK drops requests when PREF_SOUND = 1.
- gfx.s OPUTCH still said 100 characters (the font has 94 since the glyph cut): fixed.
- Tests: title_test (menu pixel-exact with the state word, toggle off / on, Controls with A S D F), sim_test keys_test.

## Bank 7 rework, code in bank 7, the rest of the sounds (BBC, 2026-11-29)
- Backgrounds: the packed file (tools/bbc_assets.py bg_file: PackBits rows in two independently LZSA2-packed halves, split at a block of 8
  rows, header [block, length of half 1]) is *SRLOADed into bank 7 at BGPACK ($A6D0; BG2 is the biggest, 5,984 bytes) by HAL_LOADBG
  (OSCLI "SRLOAD :d.Bn A6D0 7"); every room build unpacks half 1 to BGSRC = $5800 (the main screen's RAM: the shadow screen is shown), scatters
  rows into the clean room, and at the split block (BGSWITCH counts BGBLKS down) unpacks half 2 over it (HAL_BGDEC).  The group file in
  $3000-$57FF is no longer touched, so its cache survives.  Room build time is about what it was (0.5-0.8 s in the sim for room 1).
- Bank 7 is free from $8000 to $A6CF: FAR7 (far7.s, file FAR7 *SRLOADed at $8000 by !BOOT) = code + the sound scripts.  FARJSR picks the bank
  by the target: below $A400 bank 7, else bank 5.  Code in bank 7 must page no bank (it would page itself away) - it may toggle ACCCON X.
  Now there: CLRSHADOW, COPYSH (the start-up copies into the shadow RAM; SHADOWCOPY and the SNDPUT trampoline are gone: main RAM -182).
- The title program and the game-over overlay used bank 7 for their clean picture: now bank 4, with their own copy of the LZSA2 decoder
  (core lzsa2.s: LZSEG names its segment; in gover.s it is a scope GLZ).  The game's DEC7 only serves the game (groups, background halves).
- Disc: side 0 31 files (the limit): SND6 is appended to SPR6 (bank 6 $BF50 follows its end), FAR7 is the new file.
- Sounds: all 30 now (17 Thunder in the closing animation's bolt; 29 Music = the room's jingle at the end of BUILDROOM, low priority like the
  ticks: effects cut it, it never cuts one; 27 / 28 name entry).  Scripts: shadow RAM tail, bank 6 tail, bank 7 (SNDD7, after FAR7's code);
  RDB picks by address (< $80 shadow, < $A400 bank 7, else bank 6).  Bank 5 free: ~267 bytes.  Main RAM free: ~3 bytes.
- Title Sound item has three states: on (0) / fx (2: effects only, no room music) / off (1).
- Not done: the windows' lightning (every window object, open or closed: pane rectangles from boundRect, bolts XORed for three frames, then the
  panes filled black; needs the window rect in the cycle block header like the mirror, a state machine and a drawing path), the 30-tick
  "Time Bonus" box (the strip shows the message instead), the scrolling room transitions (a fade).  The band / battery "tokens" the Mac pops
  are the strip's icons (already drawn).

## Window lightning (BBC, 2026-11-29)
- Every room with a window object (open or closed: 6 of the 63 rooms): the cycle block header's flags bit 2 (tools/make_data.py), HASWIN (ZP) set by
  CYINIT_R, STORMSTART at the end of the cycle set-up schedules the first flash 120 + Randomize(120) ticks on; STORM (far7.s, bank 7, FARCALLed
  from LOGICEND through STORMTICK) flashes after that: update 1 and 3 swap paper and ink (all 16 ULA palette entries), 2 as before, 4 as before +
  Thunder (17) and the next flash Randomize(255) ticks on (Mac: 300).  FADEOUT (room change) calls STORMOFF: the paper back to white.
- Deliberate difference: the Mac draws a bolt in the window panes for three frames and fills the panes black (G-PlayActive.p DrawFlipScene);
  that needs a drawing path of its own (erase entries for a pane-sized rectangle, an XOR line plot); the whole-screen flicker costs 100 bytes of
  bank 7 and nothing in main RAM.  Test: sim_test storm_test.
- The Mac's 30-tick "Time Bonus = n" box is not drawn: the strip shows the same message for a few updates after the room change (BONUST).

## Preferences saved, menu highlight (BBC, 2026-11-29)
- The title's key and sound settings are kept in the SCORES file: 8 more bytes after the table (keys 4, sound, 2 spare, $A5; the disc file is 1,128 bytes,
  make_disc appends them; SCBUF is SCLEN + 8 on the BBC, SAVESC writes all 1,128, so the game-over overlay keeps them).  The title loads them at its
  first start (LOADPREFS, when PREF_MAGIC is not set) and saves after the Sound toggle and after Controls (SAVEPREFS: load, patch, save).  A
  write-protected disc just keeps the settings for the session.
- Menu: with the 18-line pitch the text (16 lines) started 3 lines into a 16-line bar and ran out of it; the text is now 1 line in, the bar the full
  pitch (title_assets.py toff / MENU_TOFF).

## Hang after the high-score name (BBC, 2026-11-29, user: "seems to hang after entering high score")
- Cause (by reasoning, not reproduced: the sim has no DFS): the carriage-return sound (28) was still playing when SAVESC wrote SCORES; the vsync
  event then paged bank 5 / 6 / 7 and set ACCCON X in the middle of the DFS's work.  Before the keystroke sounds no sound ever played during a save.
- Fix: QUIET (far7.s): wait up to ~1 s for the engine to go idle, then send the stop request, before every disc access a sound could overlap:
  HAL_GAMEOVER (loading GOVER: the last crash sound), the closing picture, LOADSC after the closing (thunder), SAVESC after the name.  Room builds
  already stop the sound in FADEOUT.  GOVNAME / CMD_TITLE lost their ":0." (main RAM: 2 bytes free).

## Noise like the approved previews (BBC, 2026-11-29, user: "mostly shrill clicks and beeps, not at all like the WAV files")
- The previews the user approved (build/sound_preview_v1) rendered the noise 32x too slowly (61-244 shifts a second: a low rumble); the fix
  made the previews and the game use the chip's real fixed rates (7.8 / 3.9 / 2 kHz: hiss), which is what the Master played - shrill.
- Now the game shifts the noise with tone 2 (noise control 7 = white, rate from tone 2, which stays silent) at periods 512 / 1023 / 1023 =
  244 / 122 / 122 shifts a second (tools/sound_synth.py NZPER; sound.s NZLO / NZHI, written when the rate changes): the v1 rumble, except the
  lowest rate (61 in v1, the chip's slowest via tone 2 is 122).  build/sound_preview is rendered with exactly this.  sim sound_test checks tone 2.

## Sound: pitch detection fixed, bass via periodic noise (2026-11-29)

User on hardware: the room-start tune still shrill; an up/down chirp in play that speeds up.
- Cause: sound_synth.analyse's autocorrelation locked onto its shortest lag (4464 Hz) on these smooth 22 kHz
  samples: Thunder 57/60 frames, Music 38, Bass Line 12, Beam In/Blower/Zap/Shred most of theirs were 4.4 kHz
  beeps (in the v1 previews too).  Music (29) and Bass Line (30) are really bass: 74-126 Hz and 84 Hz, mostly
  below the tone channels' 122 Hz floor.
- Now YIN (YIN_TH 0.35), 33 Hz-4 kHz.  33-122 Hz -> BASS frame: periodic noise clocked by tone 2 (silent),
  N 68-255 -> 125,000 / (15 N) Hz.  Verified on smspower.org/Development/SN76489: BBC chip = 15 bit
  register (Sega 16), periodic = loop of the register, shift on tone 2's 0->1 (once per cycle), and a noise
  control write resets the register -> the engine writes $E3 only when switching to bass (sim checks this).
- Script token $B1-$BF = bass, attenuation token-$B1, next byte N.  Engine 327 bytes (ENGINE 0x147), the
  shadow tail is exactly full; bank 7 sound data 601 bytes.
- The chirp = Bass Line (30), the Mac's BumpTheBass: faster as the room's time bonus runs out.  The Mac
  plays it only with music on (DoTheBass: if musicOn) -> SNDBASS now does nothing unless PREF_SOUND = 0.
- build/sound_preview regenerated (tone / bass / noise counts per sound).  sim sound: PASS.

## BBC "Bad program" after the high scores: fault catcher (2026-11-29)
User: "Bad program" again after the high-score table.  BASIC prints that for ANY BRK once the game has overwritten
its program area, so the real error is invisible; the sims (gover_test) pass - they trap OSCLI / OSFILE, so a
MOS / DFS-side failure cannot show there.  Not found by reading the code, so instead:
- gover.s now ends with FARCALL CHAIN7 (far7.s, bank 7): BRKV -> gover.s CATCHS (&46BF, GOVERD: nothing loads
  over it while the title runs: title code < &2E06, TSPR &3000-&3397, packed screens from &50DF), then *RUN TITLE.
- CATCH7: MODE 7, "Glider: error &nn at &xxxx" + the message + "Please note this down"; halts.  "the title
  program returned" if *RUN comes back.  title.s STARTGAME puts the old BRKV back (PREF_OLDBRK, &0AFD) before
  the game loads.  gover_test checks BRKV and a fake BRK's output.
- Next: the user's report of that screen tells where it breaks.

## C64 sound: some of the sounds (2026-11-29)
User: "tight on space, but can we at least get some of the sounds in?"
- No resident room (main program had 75 bytes).  The engine + scripts are a WINDOW of every room file without a
  mirror: SNDWIN $9D80-$9FFF (link.cfg SNDMEM, 636 of 640 bytes; MARKMEM cut to $180, marker code ends $9D53).
  Its state is in the window, so each room load starts it fresh.  Mirror rooms: silent (MIRWIN fills that space).
- SNDROOM (core CYINIT start, macro SOUNDROOM, build window): SNDOK := signature byte $5A at $9D80 (c64_assets
  asserts mirror.s's byte there differs).  IRQBODY: jsr SNDWIN+1 while SNDOK.  HAL_LOADING: $D418 := 0 (the IRQ
  is off during loads).  ovl.s TITLE / GOVER64: SNDOK := 0.  ZP $8C SNDNEW, $8D SNDOK, $8E ISNTSC (link.cfg ZP
  now ends $8B).  START detects PAL / NTSC (last raster line); NTSC runs 5 frames in 6 IRQs (50 Hz frames).
- tools/c64_sound.py: the BBC's frames (sound_synth.analyse) as SID voice 1 scripts: pulse 50 %, bass = pulse
  1/15 ($111), noise waveform at the BBC's tone-2 noise rates (F 250 / 125); attenuation -> $D418 volume.
  SID facts verified in reSID wave.h (Fout = F*C/2^24; noise shifts on accumulator bit 19's rising edge, F*C/2^20
  a second).  Tuned for NTSC (1,022,727 Hz); PAL plays 3.8 % flat.
- In (15, DATA_MAX 400): Awww, Bounce, Alarm Clock, Crunch, Drip, Energize, Fire Band, Guitar 2, Grease, Click,
  Pop, Toast Land/Launch, Zap, Little Tick.  Out: Whistle, Hey!, Beam In, Guitar 1, Shred, Blower, Yeow, Teapot,
  Strum, Score Tick, music.  Resident cost 4 bytes per SOUND call of a sound that is in: main program now 6
  bytes free - Beam In / Hey! would need resident bytes too.
- Also fixed: the C64 build was broken by last session's BBC-only FARCALL QUIET in gover.s -> macro SOUNDQUIET.
- Test: sim_test sound_test (ONLY=sound): every sound's SID frames, request rules, NTSC pacing; the room build
  loop checks SNDOK = not MIRROR for rooms 1-40.  Full c64-test + ovl test PASS.

## The disc corruption: DFS catalogue order (2026-11-29)
The catcher showed "error &00 at &7369" (CPU in screen memory) and the user's Gotek image no longer booted.
Their image (copied to build/corrupt.dsd) against the built one: only side 0 sectors 0-6 differ - the game's
SCORES save went to SECTOR 2, over !BOOT and TITLE (both still catalogued), so *RUN TITLE ran junk.
Cause: build_ssd (petscii-robots-bbc/tools/make_bbc_ssd.py, used in place) writes the catalogue in ascending
start-sector order; Acorn DFS keeps it descending and finds free space by that order.  Fix: make_disc.py
dfs_order() re-sorts both sides (asserted).  Not a game-code bug; the earlier "hang after the name" was most
likely the same thing.  The same writer in the other BBC ports has the same order - matters for any of them that
saves to its disc (not changed: another project).  The fault catcher stays (bank 7, costs nothing in play).

## Screenshots (2026-11-29, user: "3 screenshots from each version", emulators allowed)
screenshots/{bbc,c64}-{title,room1,room2}.png, in README.md (Galaforce1C64 layout).  Method: Xephyr :9 (the user's
display untouched), keys by XTEST into :9 only.  BBC: b-em -m10 (Master) with a scratch copy of b-em.cfg (sound
off), `import -display :9` of b-em's 704x553 picture, cropped.  C64: x64sc -ntsc with -remotemonitor on
127.0.0.1:6510 and the monitor's `screenshot "f" 2` (native 384x247, 2 colours; the window grab was smeared by
VICE's 1.58x scaling), cropped and doubled (nearest).  Room 1 / 2 by holding X after RETURN on the menu.

## BBC: the Mac's room wipes, Time Bonus box, lightning bolts (2026-11-30, user: "continue with the missing features ... get in all the other sound and graphics effects"; houses deferred)
Memory first: KEYS (main.s) and the room fades (bbcmark.s FADEOUT / FADEIN / SETINK) moved to bank 7 (far7.s) - they
page nothing; INKEY stays in main RAM (gover.s calls it).  Main RAM free 3 -> 96 bytes, bank 5 ~340, bank 7 ~2.2 KB
(FAR7 to &9B34, WININFO at &A3F0, link.cfg FAR7M ends there).  sim_test.py: `sim.far(addr)` calls far code with its bank.
- Room changes (G-PlaySetUp.p ScrollForward / ScrollBackward / ScrollUp / ScrollDown, Transport, Collision lightIt): FADEOUT
  (HAL_LOADING) sets WIPEDIR: the same ROOM + HOUSE as the last build (the light switch) or SIDENO 0 (Transport) = a cut ($80),
  else SIDENO (the side entered by: 3 left = forward, 4 right = backward, 2 bottom = UpAFlight, 1 top = DownAFlight); a game's
  first room (ROOMON 0) keeps the ink fade.  The old room stays in the shadow buffer while the new one builds (no fade).  main
  LOOP: after STEP has drawn the new room's first frame into the hidden buffer, FARCALL WIPEIN copies it band by band into the
  shown buffer where the old camera puts it (CELLADDR at old camera + window cell), one band a vsync (WAITV / FADEWAIT): 20
  bands of 2 cell columns (Mac: 32 x 16 px) or 16 of 2 cell rows (Mac: 19 x 18 lines), the 1 px black line at the band's
  moving edge (not over the strip row); then QUEUEFLIP shows the same picture at the new camera.  A band is read whole into
  WBIG (640 bytes, bank 7) with one ACCCON X switch and written with another: ~34,500 cycles a column band, ~29,000 a row band.
  Transport: the Mac just draws (a cut here too); the fade was our stand-in for the missing wipes.
- Time Bonus box (CheckForTimeBonus, B&W): core TIMEBONUS calls the platform macro BONUSBOX after setting the bonus (C64: empty,
  keeps the strip message).  far7.s TBBOX: SHOWSHADOW (io.s, the shadow buffer shown - the build uses main RAM), the box
  (190, 100)-(312, 117) black, the inset-1 rectangle and "Time Bonus = n" (strip font copy FONT7 in bank 7, glyph row 6 on the
  Mac's baseline 113, pen at left + 3) white, by HSPAN (room pixel spans through CELLADDR); 25 vsyncs (30 Mac ticks); BONUST 0.
  Room line 100 is in every camera's window; x is 190, or 192 when the camera is fully right.  ~110,000 cycles to draw.
- Lightning (MonitorStorm / DrawFlipScene / FrameWindow): replaces the whole-screen paper/ink flash.  make_data writes
  build/data/windows.json (per house file and room: the last window object's l t r b isOn); bbc_assets.panes() computes
  windowRgn's two rectangles exactly as FrameWindow (closed / open window) and appends a chunk (bank 7, WININFO &A3F0, 16
  bytes) to the room's chunk list (a window-only room gets a list too).  Checked: every pane of both houses is all black in
  our art, so phase 4's FillRgn black = HAL_REFRESH of the panes from the clean room (PANESBLACK), which also clears the bolt.
  The bolt table BLT (3 bytes a line of the panes' union: pane-clipped run x0, pixels) for the next bolt is made while
  waiting, one step an update (BSTATE: MAKEBOLTS ~23,000 cycles, then 7 segments of BLINE / BPEN / BROW, under ~16,000 each); the
  flash waits for it.  BOLTDRAW (DRAWALL, after the markers) draws the table's lines in the window in phases 1 and 3: a bolt
  frame costs ~40,000 cycles more than a plain one.  Pen 2x2 with QuickDraw's XOR drawn as white (the panes are black, so the
  same pixels).  Randomize over 255 (widths, the 300-tick wait): 2 x Randomize(n / 2) + Randomize(2).
- Fixed (core, both ports): TOGGLEIN kept its loop counter in CYW+1, which FLIPOBJ uses: going back into a room where a power
  switch had been used skipped objects, or (switch object 6+) ran the loop through 255 and flipped garbage.  Found by the soak.
- Sim fixes: flip() now writes ACCCON's D bit into memory as FLIPNOW does (read-modify-writes between flips
  read it back); soak_test puts the house file back when the glider flew out of the last room into the next file.
- Tests: sim_test storm_test (bolts pixel-exact against bolt_model, joints inside the union, phases, thunder, no palette,
  a second flash with another bolt), wipe_test (forward / backward / up / down every band pixel-exact against old / new /
  line; light switch and Transport cut; no palette), bonus_test (box pixel-exact at camera 0 and 24, 25 vsyncs, BONUST 0);
  `ONLY=fx make bbc-test` runs just these.  bbc-test, bbc-soak (seeds 1, 7), gover, title, c64-test: PASS.
- Not done: other houses (deferred; Combo House to be included - user 2026-11-30), About page.  The C64 has none of these
  three effects yet.

## Other houses: measurements (2026-11-30; deferred by the user, "Include Combo")
- The Mac never uses a house's pictFile (G-Initialize.p: resourceName is 'B&W Art' / 'Color Art' or the preference); every
  room of all 22 house files uses backgrounds 200-209, so our art draws every house (the old note that Glass / Hands-off need
  other art was wrong).
- Duplicates: Combo House 1 = The House, Combo 3 = Mad House (room for room); Combo 2 = The House 2 but room 22, Combo 4 = Mad
  House 2 but rooms 17, 18, 21.  House of the Rising Sun = Rising Sun 1 (rooms identical).  Combo's own files: ~91 KB packed.
- Packed (one room per LZSA2 block, BBC copies with cycle pictures): The House (+2) 94 KB, Mad House (+2) 146, Glass (+2) 126,
  Hands-off 79, Full of Stuff (+2) 141, Next Door (+2) 158, Doom 66, Rising Sun 1-3 229, Lumpy's 71, Usher 47: ~1.25 MB with
  Combo.  A .dsd has ~294 KB for houses after the fixed files (68 KB) and backgrounds (36 KB): 4-5 discs.
- Every single room fits LOADBUF (biggest 9,548 bytes); two-room groups overflow it in 9 houses.  Cycle-picture sets: up to 30
  images (CACHE_MAX allows 16 + 4) and 3,826 bytes (bank 4 has 2,622).
- Plan discussed (not decided): one disc file per house file, rooms read at an offset with OSFIND / OSARGS (PTR) / OSBGET (works
  on any DFS; avoids the 31-files-a-side limit), code in bank 7 (bank 7 code may call the MOS: HAL_PAGE keeps &F4); the picture
  cache can grow into bank 7 (chunks carry their bank).  Measuring script: the session's scratch measure.py (not kept).

## About page (BBC, 2026-12-01; user: "can we add the about page?")
- Source: G-IdleUtils.p DoAbout + idleFilter; DLOG / DITL 228 in Glider_405/Glider.r (a DeRez text listing
  of the application's resource fork: tools/rez.py reads it).  The box (400 x 200): PICT 229 (373 x 63: logo,
  "Glider 4.0", "by john calhoun", (c) 1991 Casady & Greene) at (14, 14); a 3 x 3 grid of 32 x 32 icons (items
  2-10, ICON / cicn 1246-1254) at (14, 90); PICT 228 (167 x 97: credits, "watching the stars...", the
  publisher's address) at (125, 90); Okay.  idleFilter: every 90 ticks screenNum = 1 2 3 0 ..., icons
  1228 + 9 screenNum + k (k = 0-8), plotted one by one with 2 ticks (Delay 1, twice) before each.  RETURN = Okay.
- The PICTs are version 2, 4-bit colour (tools/pict2.py: only the opcodes they use; raises on anything else).
  To 1 bit: each colour to the nearer of black / white - our reading of what a black-and-white Mac shows (the
  inverse table of a 1-bit port), not checked on a Mac.  The icons: the 1-bit ICONs (what the Mac plots in B&W).
- 373 px does not fit 320: tools/title_assets.py about_page keeps every pixel unscaled and rearranges - PICT 229
  split at column 186 (a gap between the logo and the text: asserted) and stacked, the icon grid (byte
  aligned: cell row 18, byte column 3) and PICT 228 with the Mac's 15 px between them, ~13 px below PICT 229;
  white page with the help pages' frame; "RETURN or SPACE: back to the menu" (ESCAPE too).
  Preview: build/bbc/preview_TABOUT.png.
- Title program: menu item 5 "About Glider" (the Mac: "About Glider 4.0...").  ABOUT unpacks the page to the
  screen, the icons (4 x 9 x 128 bytes, each icon 4 cell rows of 32 screen-order bytes) to bank 4 &A800 (after
  TMENU's clean copy; the game rebuilds bank 4 anyway), then 75 vsyncs (90 ticks) per set, 2 vsyncs per icon.
- Disc: both sides were at the DFS limit of 31 files, so TABOUT is one file (packed icons, then the packed page;
  each part's length after it: title.s UNPACKPE unpacks the part ending at PE and leaves PE at its start), and
  THELP1 + THELP2 became one THELP the same way (page 2, then page 1).  Side 0 still 31 files.
- Test: `make bbc-title-test` checks the page, the half-way state of a set change (icons 0-3 new, 4-8 old), sets
  1 2 3 0 at their frames, ESCAPE back, THELP loaded once.
- Found on the way: tools/bbc_assets.py layout()'s `fixed` list has 16 entries but side 0 has 18 fixed files
  (SND and FAR7 look missing), so it under-counts side 0's files by 2 - matters when more houses go on the disc.

## Idle tips (BBC title, 2026-12-01; user: "do the BBC idle", then "Attract mode", "Rewrite for the BBC")
- The Mac (G-IdleUtils.p NewMode / DoIdle / DoAnimate, G-IdleInput.p, G-Globals.p modes 1-11, STR# 131): a black
  box (298, 20)-(508, 100) on the idle picture with 4 lines (font 16, 12 pt, srcXor) at x 300, baselines 57 70 83
  96; modes 1-3 an enemy (animateRct; balloon / copter at (460, 45), dart at (435, 45)) bobbing by vertOff 4 / 3 / 4
  per DoIdle, reversing every 8 phases; modes 9-11 two objects each; NewMode(TRUE) = Randomize(11) + 1 every 159
  DoIdles (2 ticks each: 5.3 s).  SPACE on the Mac steps through the tips; there is no high-score cycling (my
  earlier note was wrong).
- BBC: after IDLE_WAIT = 250 loop passes (10 s) with no key down (OSBYTE &7A scan) the menu panel is replaced by
  the picture under it (TMENU's second packed part, unpacked to bank 4 &A800 by LOADMENU; reloaded after About,
  whose icons use the same place), then the box at (56, 116).  A new tip every IDLE_NEW = 132 passes (5.3 s at 2
  vsyncs a pass), DoAnimate every pass (the flyers' rate).  Any key: SHOWMENU, the key is swallowed (KEYS synced).
- Text with gfx.s (white ink); pictures pre-shifted and opaque (black around them) in TSPR (tools/title_assets.py
  idle_data); PUTLINE writes whole bytes but only pixels 0-1 of byte column 33 (the box ends at pixel 265).
- Clipped to the box (a change): the Mac's balloon and its black fill reach 5 lines below the box, the battery 1.
- Tips 4, 5, 8 rewritten (user's choice): Controls / Sound saved with the scores; P pauses, Q ends while paused;
  Sound on / fx / off with the Mac's sounds on the BBC's chip.  The rest are the Mac's words (… -> ..., (c), no TM).
- Memory: TSPR now loads right after the title (SPRBASE = end of BSS, &3072; ends &3E41); asserts keep THELP /
  TMENU / TABOUT above it.  The title's GOVERD segment (game-over letters, unused there) is no longer in the file.
- Found on the way: the fault catcher's entry (gover.s CATCHS, &46BF in GOVER's data) was under TABOUT's load
  address since this morning's About page.  far7.s CHAIN7 now copies it to &07F0 (link.cfg LOW ends &07EF).
- Test: `make bbc-title-test` (tips up after exactly the timer's passes, 397 passes against IdleModel over 4 tips,
  all 11 tips and 3 x 20 DoAnimates called directly, Down wakes without moving the bar); `make bbc-gover-test`.
  Preview: build/bbc/preview_TIDLE.png (all 11).

## C64: About, idle tips, room wipes (2026-12-01; user: "then works on the C64 missing features"; chose "Two pages"
## for About, and "Room wipes" only of the in-game effects - not the Time Bonus box, lightning, music / mirror sound)
- Shared code: the idle tips and the About slideshow moved from title.s into platform/bbc/title_idle.s (+ title_idle.inc
  for IDLEVARS); the includer gives IDLEKEY, ABKEY, VSYNC, KEYS, SHOWMENU, IDLE_PANELPAGE, ABOUT_SETV.  BC -> BCNT and
  the slideshow's key hook ABKEY (gover.s already has BC and KEYCHK in the C64 overlay's scope).  tools/title_assets.py
  idle_data / IdleModel / tips_text take a platform dict (IDLE_BBC; c64_ovl_assets.IDLE_C64).
- C64 menu: 4 items at pitch 18 ("About Glider" = item 3 -> MENUEXTRA).  About: TABOUT1 (PICT 229 stacked), SPACE ->
  TABICN (icons, unpacked to $8E00) + TABOUT2 (grid + PICT 228), ABSHOW at 90 frames a set; RUN/STOP on page 1: back.
- C64 idle: box at (56, 80) over the panel (78-162); IDLE_WAIT 300 / IDLE_NEW 159 passes (30 a second = the Mac's
  DoIdle rate).  TIDLE (pictures + the tips' words, $8E00) and TPANEL (the picture under the panel, $5800) are loaded
  the first time the tips come up (IDLELOAD; About clears IDLEOK as its icons use $8E00) - not at the title's start,
  where they would cost seconds of 1541 loading every time.  Tips 4 and 8 rewritten for the C64 (Z / X / joystick,
  RETURN, SPACE, V; the sounds on the SID), 5 as the BBC's.  All new packed files < 2,240 bytes (end at $C800).
  Overlay: ends $55D4 (43 bytes to CSBUF).
- C64 wipes (platform/c64/wipe.s): the old room cannot stay (the load buffer covers both screens), so the new room's
  first view (drawn with all cells white on white) gets its black ink band by band in the colour cells: the strip, then
  2 cell columns (right to left: AdvanceARoom; left to right: RetreatARoom) or 2 cell rows (top down: UpAFlight; bottom
  up: DownAFlight) a frame - 16 px a tick, the Mac's speed.  No black line at the edge (it would be on the old room's
  side, white here).  Transport (SIDENO 0) and the same room again (WROOM: the light switch): a cut; WVALID = 0 (the
  overlay clears it: a game's first room): the old fade.  The code is in the build window (segment WIPECODE, loaded
  with BUILDWIN in every room file) and runs at $C800 (BGROWS: used only during a build): HAL_ROOMREADY calls
  WIPECOPY.  FADEIN moved there too: main program 10 -> 32 bytes free.
- Tests: `make c64-ovl-test` (About pages + sets 1 2 3 0, files; tips: timer, every pass of 3 tips, all 11, 3 x 20
  DoAnimates, waking); `ONLY=fade make c64-test` (fade-out / fade-in, 4 wipes cell-exact frame by frame, both cuts).
  Previews: build/c64/preview_TABOUT1/2.png, preview_TIDLE.png.

## C64: Time Bonus box, lightning, all the sounds + music (2026-12-01; user: "do the remaining C64 effects")
Memory found (nothing in the main program: 18 bytes free after this):
- $BF40-$BFFE: the end of every room file's build window, past bitmap A's last line ($BF3F) - still there while
  the room is played (link.cfg PLAYWIN): tbbox.s's entry (124 bytes).
- $C800-$C9FF (BGROWS, used only during a build): WIPECOPY (HAL_ROOMREADY) copies PLAYCOPY there - tbbox.s's
  drawing loop and the music's script (every room's).  wipe.s now runs in place in the build window: WIPECOPY sets
  SHOWN = 0, so the first view of a new room is drawn into bitmap B and the window (bitmap A's last rows) is intact
  until WIPEIN (which the loop calls before any update) is done.
- $9300 of a room with a window (6 rooms): storm.s + its bolts (house 0 room 5, with enemies: 1,186 of 1,280 bytes).
- The play-time window's gaps, per room (tools/c64_assets.py add_sound): the sound scripts.
- Zero page: SNDV / SNDBV (jmp to the room's engine / its bass, or rts: set by SNDROOM at each build, START, the
  overlay); main BSS: HASWIN, STORMV (jmp STORM / rts: core STORMTICK); FILLSCR moved to HIRAM (FARCODE2).
Box (tbbox.s): G-PlaySetUp.p CheckForTimeBonus as the BBC's far7.s TBBOX, drawn into the bitmap shown (waits for a
  pending flip) at the room's (190, 100), moved right / down when the view starts further on (C64 view: 192 lines);
  the text rendered into the strip image with the strip's own routines (PUTTXT, HAL_PUTCH, PUTDEC: white ink on
  black, the box's colours), copied pixel by pixel with the frame; 30 frames; MAKESTRIP puts the strip back.
  Bitmap B is read with $01 = $35 (IRQRAM).  Test: `ONLY=bonus make c64-test` (two view positions, pixel-exact).
Lightning (storm.s, tools/c64_storm.py): the Mac's MonitorStorm phases as the BBC's (first flash 120 +
  Randomize(120) ticks after the build, then Randomize(300); phases 1 / 3: the bolt white in both bitmaps where each
  view shows it, 2 / 4: the panes' cells from the clean room, HAL_REFRESH; Thunder).  The bolts are made by the tool
  (FrameWindow's joints, PenSize(2, 2) Bresenham clipped to the panes, the BBC's bolt_model), seeded per room - the
  same three on every visit (the Mac: new ones each time); stored as one run per line (checked).  Core hooks: STORMFLAG
  (sta HASWIN), STORMSTART (STORMSET in the build window), STORMTICK (jsr STORMV).  Test: `ONLY=storm` (room 27: three
  bolts x four phases, both buffers, against the tool's pixels; scheduling; rts in a room without a window).
Sound (sound.s, sndeng.s, tools/c64_sound.py, c64_assets.add_sound): every sound but 27 / 28 has an id (low priority
  first: Click, Score Tick, Little Tick, Music, as the BBC).  The engine is assembled twice: SNDWIN ($9D80, rooms
  without a mirror), SNDWINM ($8E30, rooms with one: 4 and 17 have the room; 30 has 19 bytes free - silent).  Each room
  file gets its own table (STAB, after the engine) and scripts in the window's gaps, best fit: first the sounds the
  room can make (its object kinds, build/data/kinds.json from make_data; enemies: Crunch, Pop; Hey! where Transport
  arrives; Awww, Beam In, Fire Band, the ticks, the bass everywhere), then the rest while there is room; a sound
  that is not there plays nothing.  The music (29) is common, at $C800.  Bass (sndeng.s BASS, the BBC's SNDBASS):
  core SOUNDBASS -> jsr SNDBV.  Every room has all the sounds it can make (checked at build: SOUND_REPORT).  Test:
  `ONLY=sound` (rooms 1, 27, 4, 30: vectors, every sound frame-exact or silent, the music asked for, the bass's
  interval, request rules, NTSC pacing).
- Tests on the way: the objects check skips frames with a lightning flash (HASWIN and STPH: storm_test checks those);
  `ONLY=enemies make c64-test` runs the enemy rooms' objects check alone.  A room's first view now goes to bitmap B,
  so bitmap A's view can still be unset ($FF) - the storm test counts bolt pixels in whichever buffer has a view.
  Full `make c64-test`, `make c64-ovl-test`: PASS.

## Height cue, trial (both ports, 2026-12-01; user: "let's try it out")
The Mac shows the whole room, so the shadow on the floor (kFloorVert 325) always says where the glider is over the
floor; our windows (BBC 248 lines, C64 192) lose it when the camera looks at the upper part.  Trial: the shadow is
pinned to the window's last 11 lines when the floor is below them - BBC render.s DRAWALL: SY = min(FLOORY, CAMY * 8
+ 245); C64 main.s (sprite registers): screen y = min(FLOORY - VIEWY * 8, 189).  Drawn as the shadow (over whatever
is there: it can look like it is on the furniture).  Models in both sim_tests have the rule; `make bbc-test`,
`make c64-test` PASS.  `ONLY=cue make c64-test` renders build/c64/height_cue.png.  C64 main program: 8 bytes free.

## Every house on the BBC (2026-12-01; user: all the houses, a menu with disc swaps, BBC first, C64 later; then
## "Program on every disc")
- Data: tools/make_data.py --all (CHAINS: 11 houses, the first file of each; House of the Rising Sun 1 left out =
  House of the Rising Sun) -> build/data/houses/<c>/: R<k><rr> one room per file, H<k>, SCORES, windows / kinds /
  chain.json.  All 701 rooms build (biggest room file 8,576 bytes).  The old two-room files overflowed in 6 houses.
- House files (tools/bbc_assets.py house_files): build/bbc/houses/H<chain letter><file>: [the chain's high scores,
  1,120 bytes, file 0 only] header (202) room index (40 x offset 3 + length 2) then per room an LZSA2 block (the room
  file + its picture chunks).  1,437 KB in all (Combo stored in full: 243 KB).
- Picture cache: CACHE_MAX 20 -> 34 (rooms have up to 30 cycle pictures): CBASE / SHREDI / CHDR moved to bank 5
  &BF60 (B5 shrunk), pictures in bank 4 (2,622 bytes) and bank 7 &9E00-&A3EF (CACHE7; FAR7M capped at &9E00);
  worst room 3,826 bytes.  CHDR no longer padded per room.
- Load: ROOMSPERFILE = 1 (as the C64).  far7.s HOPEN (HAL_LOADHOUSE): opens H<PREF_HOUSE+A><HOUSE> on drive
  PREF_HDRV bit HOUSE, reads the header to HDR and the index to HFIDX (bank 7), keeps the file open (HFH); HROOM
  (HAL_LOADGROUP): OSARGS + OSBGET (any DFS) the block to end at ROOMPACKEND (&7E00: main screen RAM, not shown during a
  build) and unpacks it to LOADBUF: a room's data must end by &5800 (asserted per room), its picture list may run on
  past it (Hands-off House room 17: 10,393 bytes with its pictures).  Such a room is not kept as cached (CACHEDGRP
  $FF).  HCLOSE at game over.  Main RAM: io.s lost the old group/house loaders (169 bytes free now).
- Scores: scores.s BBC: SCBLK reads / writes the first 1,120 bytes of the chain's file 0 (OSFIND $40 / $C0, OSBGET /
  OSBPUT) under SAFE (BRKV caught: C=1).  Preferences: title.s PREFS file (8 bytes: keys, sound, house, -, $A5).
  gover.s CSBUF &4C00 -> &4C10 (10 bytes over; TCSPR still ends by &5800: make_disc.py asserts).
- Discs (tools/bbc_assets.py disc_layout, FIXED reserves for side 0's program + B0-B9 + PREFS, checked against the
  real sizes by make_disc.py): chains first fit (The House on disc 1, then biggest first), every side assignment of a
  disc's files tried.  6 discs: 1 The House + Next Door, 2 Combo, 3 Rising Sun, 4 Mad House + Hands-off, 5 Full of
  Stuff + Lumpy's + Usher, 6 Glass + Doom.  title_assets writes the layout it used (houses/layout.json): make_disc.py
  uses that file.
- Title: menu item 6 "Choose house" (7 items, pitch 18; the key hint one line at 246); the house chosen on line 236
  ("House: <name>  (disc n)", DRAWHOUSE); CHOOSE lists all 11 with their discs; DISCCHK (Start game, High scores):
  OSFILE 5 on the house's file 0, else "Please put in disc n / for <house> / then press SPACE" until it is there or
  ESCAPE.  PREF_HOUSE / PREF_HDRV (&0AF4 / &0AF5) tell the game.
- Tests: sim_test.py emulates OSFIND / OSARGS / OSBGET / OSBPUT on copies of the house files; `make bbc-test` PASS
  (The House through its file); `ONLY=houses make bbc-test`: all 701 rooms built and compared + cycle logic in every
  room with cycle objects; title_test: Choose house (screen pixel-exact), Glass House chosen and saved, the disc
  prompt, disc 6 in -> the game; gover_test: the scores written into HA0.  soak_test.py: HOUSE=c.
- Found by the all-houses check (House of the Rising Sun 2 room 7's kettle, 300 rooms into the run): the core compared
  times with GTICK (16 bits, +2 an update: past 32,768 after ~11 minutes of play) as true signed numbers (sbc / bvc / eor
  #$80), so a time on the other side of 32,768 looked far off - kettles / outlets / toast / fish (cycles.s TICKPAST), the
  enemies' entry (anim.s) and the burnt glider's fade (logic.s) stalled until GTICK came round.  Now the sign of the
  16-bit difference (wraps right for gaps under 32,768); cycle_ref.py the same.  The lightning's wait (far7.s / c64
  storm.s) compared unsigned: now the same rule.  Both ports.
- Not changed (noted): the Mac's first kettle / outlet time is reset := position + Randomize(120) as an absolute tick, and
  the Mac's TickCount is large (time since boot), so a kettle steams as soon as its room starts; GTICK starts at 0 with
  each game, so early in a game it waits up to ~3 s.

## C64 other houses: measured, paused (2026-12-01; user: "Pause C64 houses")
Measured with the all-houses data (make_data --all, 721 rooms) against the C64 room file layout (play-time window
$8D80-$9FFF = 4,736 bytes; the code windows at fixed addresses: enemies $9800 976 bytes, markers $9C00 340, sound $9D80
289 + table, mirror cache + code $9160-$9FE8 ~3.7 KB, lightning $9300 582 + bolts; build code from file offset $3000):
- As the layout is: 70 rooms fail (data into a code window, mirror + enemies: 23 rooms), 39 more once the code is added
  (lightning's window taken by data in window rooms, room files over $3000, sounds without room).
- Even with each module placed anywhere in the window (relocation: not built), dropping extras in the order markers,
  lightning, sound, mirror reflection: 632 rooms keep everything, 86 lose something (32 mirror rooms their reflection),
  3 do not fit at all: House Full of Stuff 11 (4,597 bytes of data + enemies), Next Door 2 rooms 10 and 18.
- Options offered: shrink first (mirror reflection shifted at run time instead of the 8-shift 2,240-byte cache; room
  data packed / unpacked on use), degrade gracefully, require an REU, pause.  The user paused it: the C64 keeps The
  House.  tools/c64_assets.py is back to The House (the all-houses attempt was undone; the measuring scripts were not
  kept - the method: room_file's window length per room + the module sizes from build/c64/*WIN*.bin).

## C64 other houses: shrunk, House of Doom included (2026-12-01; user: "do the shrinking, and then include the houses that fit without no further feature loss")
Result: **The House and House of Doom** (40 rooms) fit every room with no feature lost; the other nine do not
(numbers below).  One disc per house (`make c64-disk`: glider-c64.d81 = The House, glider-c64-house-of-doom.d81;
`./run-c64.sh --house house-of-doom`); the program is the same on every disc, the title menu is unchanged (no house
choice on the C64: the disc is the house).  The release zip carries every glider-c64-*.d81.

What was shrunk / rearranged (all in the play-time window $8D80-$9FFF, 4,736 bytes):
- Mirror: ONE cached picture (srcNum * 8 + shift is the key, CKEY) instead of eight pre-shifted ones: -1,960 bytes.
  MBUILD takes ~13,000 cycles when the key changes; a glider moving 3 px an update in room 4 still gets 2 frames an
  update (mirfps check, 292 of 299 updates), so no slower in that test.  mirror_test still pixel-exact.
- The items' 'with' bytes (the collectibles as drawn, only the room build uses them) leave the play-time block: the
  room's items block has headers + 'without' bytes (REMOVEITEM), a second block (headers + 'with') follows the dark
  overlay (core rooms.s ITEMS_R finds it there; `ITEMS_SPLIT` in platform.inc; the BBC is unchanged).  Saves
  ~40 % of the items in the biggest rooms (the overlay area grows by the same: see "ovl" below).
- One sound engine place (SNDWIN $9E9F, its table at SNDTAB $9FC7) in every room, so room 30 of The House has sound
  now; the engine was assembled twice (SNDWINM) before.
- Code modules sit at FIXED slots stacked from the top (platform.inc): sound $9E9F-$9FFF, mirror (cache $97A8, clip
  masks $98C0, code $9910) or vent markers ($9D3F) in the same slot, enemies $93D8, lightning $9148.  Everything
  else (the items + cycle block, the picture tables, EACH picture, the lightning's bolts, the sound scripts) goes
  best-fit into the gaps round the slots the room does not use (tools/c64_assets.py room_window / Gaps); the
  pictures' addresses are in their descriptors, the bolts' in STHSRC (patched into LIGHTWIN.bin), the scripts' in the
  room's STAB table (layout.json: written by room_files, read by add_code).  Two-phase as before: room_files before
  the program is assembled (slot extents from platform.inc), add_code after (puts the code in).
- The bolts' x is 9 bits now (second byte's bit 7): Glass House / Hands-off House windows are wider than 255 px.
- Files: build/c64/data/<chain>/G<house file><room - 1>, layout.json, houses.json (the chains whose every room
  fits: what make_disc writes discs for); `python3 tools/c64_assets.py` prints each chain's verdict.
- sim_test.py: CHAIN=n picks the chain the simulated disc serves; `CHAIN=6 ONLY=houses` builds every room (pixel
  exact against the model) and flies each for 60 updates against the model (objects, enemies, mirror, markers):
  House of Doom PASS (2m44s).  Other tests: the full c64-test passes for The House.
- Tried and dropped: the unused load-buffer stretches $C580-$C5FF / $C700-$C7FF are NOT free (the band's and score's
  sprite slots, SPRTMP / the burning glider's BURNBUF).  The files stay at BUILD_OFF + the build code (the in-place
  unpacking needs the packed file's last few bytes to be literals: a zero tail overran).

Why the others don't fit (bytes short in the worst rooms, `short2.py` method: free window after the slots minus the
pieces; "ovl" = the overlays + the build items block run that far past $3000, where the build code starts):
- Mad House / Combo House: -934 (a room with enemies + a window), -648, -492, ...; one room ovl +279.
- Glass House: windows everywhere (bolts 1-1.5 KB), 5 rooms ovl +94 .. +2,164; worst -3,734.
- Hands-off House: -415, -372, -237 and two rooms ovl +531 / +892.
- House Full of Stuff / Next Door: -1,380 .. -15 (9 / 7 rooms).   Lumpy's Home: -909 .. -332 (6 rooms).
- House of the Rising Sun (120 rooms): -474 (mirror + enemies), -410 (enemies + window), -314, -264, -88, -40.
- Usher House: -944 (enemies + window + ...), -37.
Left to try, with what each would give: the enemies' code per kind (RESETAN has all three kinds' start values: ~150
in enemy rooms), the bolts packed (6 bytes a line now, window rooms), the always-wanted sounds (Awww 53, Beam In 103,
bass 35 ...: ~200 bytes in every room) in PLAYCOPY / PLAYWIN's tail (74 + 68 spare bytes), the slots' slack (~25),
the clip masks computed (MIRCOLM 80), an overlay area big enough (the build code at $C000 moved up past the load
buffer is not possible: WIPEIN / PLAYWIN must stay below the screen).  The Rising Sun (-474 worst) needs about all of
them.

## Shared code, second round (2026-12-14)
The tests and `make_disc.py` no longer reach into the petscii-robots-bbc port for `sim6502` / `make_bbc_ssd` (`SIM6502_DIR`): `tools/sim6502.py` and `tools/dfs.py` are stand-ins for rad-tools `common/sim6502.py` and `bbc/dfs.py`, `lzsa2_test.py` takes ca65 / ld65 from `toolcfg`. Finding rad-tools: `tools/radtools.py` (generated bootstrap), the standard Makefile search and `mk/port.mk` (release, publish, check-release). Built: all six BBC discs, both C64 discs, the C64 PRG and both zips' contents are byte-identical to before.
