# Glider 4.0 -> BBC Master and C64: port notes

Upstream: softdorothy/Glider4 (MIT). Originals untouched; our work lives in tools/, mockup/,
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
  mockup, clean.  Run: ./run-bbc.sh, ./run-c64.sh [--d64].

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
- Mock-up (mockup/) proved it: 0-3 enemies well inside 25 fps, 6 at the limit.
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
- Not done: credits / about page (the Mac's text is not in our files, and I did not want to
  invent credits - say if you want one), house selection (one chain on the disc), sound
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
- Sound: NOT done.  tools/sound_extract.py reads the PCM out of snd.r (DoTheSound(n) = resource
  1000 + n, 22,257 Hz, 30 sounds, 0.03-2.8 s); tools/sound_synth.py converts each to SN76489
  frames (20 ms: one tone channel + noise, 2 dB steps) and writes WAVs of original and conversion
  to build/sound_preview/ (`make sound-preview`).  663 frames in all (music 141).  Waiting for the
  user to listen: engine = direct SN76489 writes from the vsync event (the OS handler is
  already in IRQ context) with per-effect segment scripts; the data + engine need ~1 KB of bank
  5 (cache boundary moves again, tables to bank 4) - see the plan in the 2026-11-22 chat.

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
